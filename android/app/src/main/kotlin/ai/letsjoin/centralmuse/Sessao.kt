package ai.letsjoin.centralmuse

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.os.Message
import android.util.Base64
import android.webkit.PermissionRequest
import android.view.View
import android.view.ViewGroup.LayoutParams
import android.view.ViewGroup.LayoutParams.MATCH_PARENT
import android.webkit.RenderProcessGoneDetail
import android.webkit.ValueCallback
import android.webkit.WebChromeClient
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.webkit.WebViewCompat
import kotlinx.coroutines.delay
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withTimeoutOrNull
import org.json.JSONObject
import org.json.JSONTokener
import java.io.File
import kotlin.coroutines.resume

/** Uma conta aberta: página oficial do Muse num perfil web só dela. Tudo roda na thread principal. */
class Sessao(val id: String, private val tela: Activity, private val endereco: Endereco, private val palco: (View) -> Unit) {
    var situacao by mutableStateOf(Situacao.CARREGANDO)
        private set
    var pedidos by mutableStateOf(emptyList<Pedido>())
        private set
    var pagina by mutableStateOf<WebView?>(null)
        private set
    /** Janela que a página abriu (login com outro serviço, por exemplo). */
    var janelaExtra by mutableStateOf<WebView?>(null)
        private set
    var escolherArquivo: ((Intent, ValueCallback<Array<Uri>>) -> Unit)? = null
    var pedirPermissoes: ((Array<String>, (Boolean) -> Unit) -> Unit)? = null
    /** Último avatar visto deste agente, guardado para aparecer já na abertura. */
    var avatar by mutableStateOf<File?>(null)
        private set
    /** O nome do agente, como o Muse o escreve. */
    var nomeNoMuse: String? = null
        private set
    /** Quando cada pedido apareceu pela primeira vez. */
    val vistoEm = mutableMapOf<String, Long>()
    private var avatarNaPagina: String? = null
    private val pastaDeAvatares = File(tela.filesDir, "avatares")

    private var lendo = false
    private val fonte by lazy { tela.assets.open("ponte.js").bufferedReader().readText().trim() }

    init {
        avatar = arquivosDeAvatar().firstOrNull()
    }

    fun abrir() {
        if (pagina != null) return
        // Sempre VISIBLE: o Muse só desenha a página visível. Quem cobre é a tela nativa, por cima.
        pagina = novaPagina(principal = true).also(palco)
        situacao = Situacao.CARREGANDO
        irParaInicio()
    }

    fun pausar() {
        fecharJanelaExtra()
        pagina?.descartar()
        pagina = null
        pedidos = emptyList()
        situacao = Situacao.PAUSADA
    }

    fun irParaInicio() = pagina?.loadUrl(endereco.inicio)
    fun recarregar() = pagina?.let { if (it.url == null) it.loadUrl(endereco.inicio) else it.reload() }

    fun fecharJanelaExtra() {
        janelaExtra?.descartar()
        janelaExtra = null
    }

    @SuppressLint("SetJavaScriptEnabled")
    private fun novaPagina(principal: Boolean) = WebView(tela).apply {
        // Antes de qualquer outro uso: depois disso o perfil não pode mais ser trocado.
        WebViewCompat.setProfile(this, perfil(this@Sessao.id))
        layoutParams = LayoutParams(MATCH_PARENT, MATCH_PARENT)
        settings.javaScriptEnabled = true
        // O avatar do Muse é um vídeo mudo em loop: sem isto ele só começaria depois de um toque.
        settings.mediaPlaybackRequiresUserGesture = false
        settings.domStorageEnabled = true
        settings.setSupportMultipleWindows(true)
        settings.allowFileAccess = false
        settings.allowContentAccess = false
        webViewClient = Cliente(principal)
        webChromeClient = Moldura()
    }

    // ---------- Leitura ----------

    suspend fun ler() {
        val web = pagina ?: return
        if (lendo || situacao == Situacao.FALHA || (situacao == Situacao.CARREGANDO && web.progress < 100)) return
        if (!endereco.permitePonte(web.url)) {
            pedidos = emptyList()
            situacao = if (web.url == null) Situacao.CARREGANDO else Situacao.FORA_DO_MUSE
            return
        }
        lendo = true
        try {
            val leitura = chamar("JSON.stringify(p.estado())")?.let { runCatching { Leitura.de(it) }.getOrNull() } ?: return
            if (pagina !== web) return
            pedidos = leitura.pedidos
            leitura.nome?.let { nomeNoMuse = it }
            pedidos.forEach { vistoEm.getOrPut(it.id) { System.currentTimeMillis() } }
            atualizarAvatar(leitura.avatar)
            if (pagina !== web) return
            situacao = when (leitura.situacao) {
                "entrar" -> Situacao.ENTRAR
                "pronto" -> Situacao.PRONTO
                "trabalhando" -> Situacao.TRABALHANDO
                else -> Situacao.DESCONHECIDA
            }
        } finally {
            lendo = false
        }
    }

    // ---------- Avatar ----------

    private fun arquivosDeAvatar() = pastaDeAvatares.listFiles { f -> f.name.startsWith("$id-") }.orEmpty().toList()

    /** A ponte devolve o vídeo por promessa e o WebView não espera promessas: guarda numa variável e busca. */
    private suspend fun atualizarAvatar(novo: String?) {
        if (novo == null || novo == avatarNaPagina) return
        chamar("(window.__cm = null, p.baixarAvatar(${JSONObject.quote(novo)}).then(b => window.__cm = b || '', () => window.__cm = ''), 'ok')") ?: return
        var base64: String? = null
        for (i in 0 until 40) {
            delay(150)
            base64 = chamar("window.__cm")
            if (base64 != null) break
        }
        chamar("(delete window.__cm, 'ok')")
        val dados = base64?.takeIf { it.isNotEmpty() }?.let { runCatching { Base64.decode(it, Base64.DEFAULT) }.getOrNull() } ?: return
        avatarNaPagina = novo
        val destino = File(pastaDeAvatares, "$id-${dados.contentHashCode().toUInt()}.mp4")
        if (destino == avatar) return
        val velhos = arquivosDeAvatar()
        runCatching {
            pastaDeAvatares.mkdirs()
            destino.writeBytes(dados)
        }.onSuccess {
            avatar = destino
            velhos.filter { it != destino }.forEach(File::delete)
        }
    }

    fun apagarAvatar() {
        arquivosDeAvatar().forEach(File::delete)
        avatar = null
        avatarNaPagina = null
    }

    fun esquecerLeitura() {
        pedidos = emptyList()
        if (pagina != null) situacao = Situacao.DESCONHECIDA
    }

    // ---------- Ações, sempre a partir de um toque da pessoa ----------

    suspend fun entregar(texto: String, apertar: Boolean): Entrega {
        if (pagina == null) return Entrega("Agente pausado", Tom.ATENCAO)
        val t = JSONObject.quote(texto)
        val escrita = chamar("p.escrever($t)") ?: return Entrega("Página fora do Muse", Tom.ATENCAO)
        if (escrita != "ok") return Entrega(motivo(escrita), Tom.ATENCAO)
        if (!apertar) return Entrega("Texto no campo, falta enviar", Tom.CERTO)

        var clique = "desligado"
        for (i in 0 until 15) {
            delay(200)
            clique = chamar("p.apertarEnviar($t)") ?: "sem_campo"
            if (clique != "desligado") break
        }
        // Texto ficou no campo: a pessoa vê e decide. O app não tenta de novo.
        if (clique != "ok") return Entrega("${motivo(clique)}. O texto ficou no campo", Tom.ATENCAO)
        repeat(20) {
            delay(200)
            if (chamar("p.conferir($t)") == "enviado") return Entrega(ENVIADO, Tom.CERTO)
        }
        return Entrega("Toquei em enviar, mas a página não confirmou", Tom.ATENCAO)
    }

    /** Devolve `null` se o botão certo foi apertado, ou o motivo da recusa. */
    suspend fun decidir(pedido: Pedido, opcao: Opcao): String? {
        val r = chamar("p.decidir(${JSONObject.quote(pedido.id)}, ${JSONObject.quote(opcao.rotulo)})") ?: "sumiu"
        if (r != "ok") return motivo(r)
        pedidos = pedidos.filter { it.id != pedido.id }
        return null
    }

    suspend fun diagnostico() = chamar("JSON.stringify(p.diagnostico(), null, 2)") ?: "A página atual não é a do Muse, então nada foi lido."

    private fun motivo(codigo: String) = when (codigo) {
        "entrar" -> "Precisa entrar na conta"
        "sem_campo" -> "Não achei o campo de mensagem"
        "rascunho" -> "Já existe um rascunho no campo"
        "nao_escreveu" -> "A página não aceitou o texto"
        "mudou" -> "O texto do campo mudou"
        "sem_botao" -> "Não achei o botão de enviar"
        "desligado" -> "O botão está desativado na página"
        "sumiu" -> "O pedido mudou ou já foi respondido"
        "ambiguo" -> "Há pedidos iguais. Responda na conversa"
        else -> "Falha inesperada"
    }

    /** Roda a ponte e não deixa nada dela na página. O script confere o endereço de novo antes de agir. */
    private suspend fun chamar(expressao: String): String? {
        if (!endereco.permitePonte(pagina?.url)) return null
        val hospedes = endereco.hospedes.joinToString(",") { "'$it'" }
        val bruto = avaliar("(() => { if (![$hospedes].includes(location.hostname)) return null; const p = $fonte; return $expressao; })()")
        return bruto?.let { JSONTokener(it).nextValue() as? String }
    }

    internal suspend fun avaliar(js: String): String? = withTimeoutOrNull(5000) {
        suspendCancellableCoroutine { c -> pagina?.evaluateJavascript(js) { if (c.isActive) c.resume(it) } ?: c.resume(null) }
    }

    // ---------- Navegação ----------

    private inner class Cliente(val principal: Boolean) : WebViewClient() {
        override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean {
            val esquema = request.url.scheme?.lowercase()
            if (esquema == "https" || esquema == "http") return false
            if (request.hasGesture() && (esquema == "mailto" || esquema == "tel")) {
                try { tela.startActivity(Intent(Intent.ACTION_VIEW, request.url)) } catch (_: ActivityNotFoundException) {}
            }
            // `hatch://` e `intent://` abririam o app oficial com a conta errada.
            return true
        }

        override fun onPageStarted(view: WebView, url: String?, favicon: android.graphics.Bitmap?) {
            if (principal) situacao = Situacao.CARREGANDO
        }

        override fun onPageFinished(view: WebView, url: String?) {
            if (principal && situacao == Situacao.CARREGANDO) situacao = Situacao.DESCONHECIDA
        }

        override fun onReceivedError(view: WebView, request: WebResourceRequest, error: WebResourceError) {
            if (!principal || !request.isForMainFrame) return
            pedidos = emptyList()
            situacao = Situacao.FALHA
        }

        override fun onRenderProcessGone(view: WebView, detail: RenderProcessGoneDetail): Boolean {
            // O Android matou a página por memória. O login está no perfil: basta reabrir.
            if (principal) {
                pausar()
                abrir()
            } else fecharJanelaExtra()
            return true
        }
    }

    private inner class Moldura : WebChromeClient() {
        /** Microfone e câmera só para a página do Muse, e só se o Android autorizar. */
        override fun onPermissionRequest(request: PermissionRequest) {
            val quer = request.resources.mapNotNull {
                when (it) {
                    PermissionRequest.RESOURCE_AUDIO_CAPTURE -> it to Manifest.permission.RECORD_AUDIO
                    PermissionRequest.RESOURCE_VIDEO_CAPTURE -> it to Manifest.permission.CAMERA
                    else -> null
                }
            }
            val pedir = pedirPermissoes
            if (quer.isEmpty() || pedir == null || !endereco.permitePonte(request.origin.toString())) return request.deny()
            pedir(quer.map { it.second }.toTypedArray()) { sim -> if (sim) request.grant(quer.map { it.first }.toTypedArray()) else request.deny() }
        }

        override fun onCreateWindow(view: WebView, isDialog: Boolean, isUserGesture: Boolean, resultMsg: Message): Boolean {
            if (!isUserGesture) return false
            fecharJanelaExtra()
            val nova = novaPagina(principal = false)
            janelaExtra = nova
            (resultMsg.obj as WebView.WebViewTransport).webView = nova
            resultMsg.sendToTarget()
            return true
        }

        override fun onCloseWindow(window: WebView) {
            if (window === janelaExtra) fecharJanelaExtra()
        }

        override fun onShowFileChooser(webView: WebView, retorno: ValueCallback<Array<Uri>>, params: FileChooserParams): Boolean {
            (escolherArquivo ?: return false)(params.createIntent(), retorno)
            return true
        }
    }

    companion object {
        const val ENVIADO = "Enviado"
        fun perfil(id: String) = "conta-$id"
        private fun WebView.descartar() {
            stopLoading()
            (parent as? android.view.ViewGroup)?.removeView(this)
            destroy()
        }
    }
}
