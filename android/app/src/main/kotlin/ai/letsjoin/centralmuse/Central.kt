package ai.letsjoin.centralmuse

import android.app.Activity
import android.content.Context
import android.view.ViewGroup.LayoutParams.MATCH_PARENT
import android.widget.FrameLayout
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.webkit.ProfileStore
import androidx.webkit.WebViewFeature
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

data class Pendencia(val conta: Conta, val sessao: Sessao, val pedido: Pedido) {
    val id get() = "${conta.id}-${pedido.id}"
}

class Central(private val tela: Activity, private val livro: LivroDeContas = LivroDeContas(tela), private val endereco: Endereco = Endereco.MUSE) {
    val contas = mutableStateListOf<Conta>()
    val sessoes = mutableStateMapOf<String, Sessao>()
    val entregas = mutableStateMapOf<String, Entrega>()
    val foraDoDisparo = mutableStateMapOf<String, Unit>()
    var disparando by mutableStateOf(false)
        private set
    var aviso by mutableStateOf<String?>(null)
    var aberta by mutableStateOf<String?>(null)
        private set

    /** Sem perfis separados as contas se misturariam, então o app se recusa a abrir contas. */
    val temPerfis = WebViewFeature.isFeatureSupported(WebViewFeature.MULTI_PROFILE)

    /** Todas as páginas ficam aqui, sempre montadas e com tamanho real. Só a escolhida aparece. */
    val palco = FrameLayout(tela)
    private val ajustes = tela.getSharedPreferences("ajustes", Context.MODE_PRIVATE)
    private var podeGravar = true

    private val leituraSalva = mutableStateOf(ajustes.getBoolean("leitura", true))
    var leitura: Boolean
        get() = leituraSalva.value
        set(v) {
            leituraSalva.value = v
            ajustes.edit().putBoolean("leitura", v).apply()
        }

    init {
        if (temPerfis) {
            apagarPerfisRemovidos()
            try {
                contas += livro.ler()
            } catch (_: Exception) {
                podeGravar = false
                aviso = "Não consegui ler a lista de contas. Nada será sobrescrito."
            }
            contas.forEach(::ligar)
        }
    }

    private fun ligar(conta: Conta) {
        val s = Sessao(conta.id, tela, endereco) { palco.addView(it, FrameLayout.LayoutParams(MATCH_PARENT, MATCH_PARENT)); mostrar() }
        sessoes[conta.id] = s
        if (conta.pausada) s.pausar() else s.abrir()
    }

    fun abrirConta(id: String?) {
        aberta = id
        mostrar()
    }

    /** Todas continuam visíveis para a página; a escolhida vai para a frente. */
    private fun mostrar() {
        sessoes[aberta]?.pagina?.bringToFront()
    }

    // ---------- Contas ----------

    /** Um toque: entra um agente com a próxima cor livre e abre o login. O nome vem do Muse depois. */
    fun adicionarAgente() {
        val cor = Cor.entries.firstOrNull { c -> contas.none { it.cor == c } } ?: Cor.entries[contas.size % Cor.entries.size]
        abrirConta(adicionar(cor = cor).id)
    }

    fun adotarNomes() {
        var mudou = false
        contas.indices.forEach { i ->
            val nome = sessoes[contas[i].id]?.nomeNoMuse
            if (nome != null && nome != contas[i].nome) {
                contas[i] = contas[i].copy(nome = nome)
                mudou = true
            }
        }
        if (mudou) gravar()
    }

    fun adicionar(nome: String = SEM_NOME, cor: Cor): Conta {
        val conta = Conta(nome = nome, cor = cor)
        contas += conta
        ligar(conta)
        gravar()
        return conta
    }

    fun editar(id: String, mudanca: (Conta) -> Conta) {
        val i = contas.indexOfFirst { it.id == id }.takeIf { it >= 0 } ?: return
        val antes = contas[i]
        contas[i] = mudanca(antes)
        if (antes.pausada != contas[i].pausada) sessoes[id]?.run { if (contas[i].pausada) pausar() else abrir() }
        gravar()
    }

    /** Tira a conta do app e apaga o login deste aparelho. Não mexe na conta na Meta. */
    fun remover(id: String) {
        if (aberta == id) abrirConta(null)
        sessoes.remove(id)?.run { pausar(); apagarAvatar() }
        contas.removeAll { it.id == id }
        entregas.remove(id)
        foraDoDisparo.remove(id)
        gravar()
        ProfileStore.getInstance().getProfile(Sessao.perfil(id))?.run {
            cookieManager.removeAllCookies(null)
            cookieManager.flush()
            webStorage.deleteAllData()
        }
        // O Android só deixa apagar a pasta do perfil na próxima abertura do app.
        ajustes.edit().putStringSet("apagar", ajustes.getStringSet("apagar", emptySet())!! + Sessao.perfil(id)).commit()
    }

    private fun apagarPerfisRemovidos() {
        val restantes = ajustes.getStringSet("apagar", emptySet())!!.filterTo(mutableSetOf()) { nome ->
            runCatching { ProfileStore.getInstance().deleteProfile(nome) }.isFailure
        }
        ajustes.edit().putStringSet("apagar", restantes).apply()
    }

    private fun gravar() {
        if (!podeGravar) return
        try { livro.gravar(contas) } catch (e: Exception) { aviso = "Não consegui salvar a lista de contas." }
    }

    fun mover(id: String, passo: Int) {
        val i = contas.indexOfFirst { it.id == id }
        val para = i + passo
        if (i < 0 || para !in contas.indices) return
        contas.add(para, contas.removeAt(i))
        gravar()
    }

    fun limparEntregas() {
        if (!disparando && entregas.values.all { it.texto == Sessao.ENVIADO }) entregas.clear()
    }

    fun encerrar() = sessoes.values.forEach { it.pausar() }

    // ---------- Leitura ----------

    val pendencias get() = contas.flatMap { c -> sessoes[c.id]?.let { s -> s.pedidos.map { Pendencia(c, s, it) } } ?: emptyList() }

    suspend fun acompanhar(): Nothing = coroutineScope {
        while (true) {
            // Cada página é lida por conta própria: uma travada não segura as outras.
            sessoes.values.forEach { if (leitura) launch { it.ler() } else it.esquecerLeitura() }
            delay(1500)
            adotarNomes()
        }
        @Suppress("UNREACHABLE_CODE") error("nunca chega aqui")
    }

    // ---------- Disparo ----------

    val destinatarios get() = contas.filter { it.id !in foraDoDisparo && !it.pausada }

    suspend fun disparar(texto: String, apertar: Boolean) {
        val alvos = destinatarios
        if (disparando || alvos.isEmpty() || texto.isBlank()) return
        disparando = true
        entregas.clear()
        alvos.forEach { entregas[it.id] = Entrega("Enviando", Tom.ANDAMENTO) }
        try {
            coroutineScope { alvos.forEach { c -> sessoes[c.id]?.let { s -> launch { entregas[c.id] = s.entregar(texto, apertar) } } } }
        } finally {
            disparando = false
        }
    }
}
