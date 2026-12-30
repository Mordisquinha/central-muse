package ai.letsjoin.centralmuse

import android.graphics.SurfaceTexture
import android.media.MediaPlayer
import android.provider.Settings
import android.view.Surface as TelaDeVideo
import android.view.TextureView
import java.io.File
import kotlinx.coroutines.delay
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.semantics.clearAndSetSemantics
import android.graphics.Color as AndroidColor
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.view.ViewGroup
import android.webkit.ValueCallback
import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import kotlinx.coroutines.launch

@Composable
fun Tema(conteudo: @Composable () -> Unit) {
    val escuro = isSystemInDarkTheme()
    val contexto = LocalContext.current
    val cores = when {
        Build.VERSION.SDK_INT >= 31 -> if (escuro) dynamicDarkColorScheme(contexto) else dynamicLightColorScheme(contexto)
        else -> if (escuro) darkColorScheme() else lightColorScheme()
    }
    MaterialTheme(colorScheme = cores, content = conteudo)
}

private enum class Aba(val titulo: String, val icone: Int) {
    AGENTES("Agentes", R.drawable.ic_agentes), TODOS("Todos", R.drawable.ic_enviar), APROVACOES("Aprovações", R.drawable.ic_aprovar)
}

@OptIn(ExperimentalMaterial3Api::class, ExperimentalLayoutApi::class)
@Composable
fun Raiz(
    central: Central,
    atualizacao: Atualizacao,
    abrirSeletor: (Intent, ValueCallback<Array<Uri>>) -> Unit,
    pedirPermissoes: (Array<String>, (Boolean) -> Unit) -> Unit,
) {
    var aba by rememberSaveable { mutableStateOf(Aba.AGENTES) }
    var ficha by remember { mutableStateOf<Conta?>(null) }
    var removendo by remember { mutableStateOf<Conta?>(null) }
    val aberta = central.contas.firstOrNull { it.id == central.aberta }
    central.sessoes.values.forEach {
        it.escolherArquivo = abrirSeletor
        it.pedirPermissoes = pedirPermissoes
    }

    Surface(Modifier.fillMaxSize(), color = MaterialTheme.colorScheme.background) {
        Box {
            // Por baixo de tudo: as páginas oficiais, sempre montadas para continuar vivas.
            Column(Modifier.fillMaxSize()) {
                BarraDoAgente(aberta, central, { ficha = aberta }, { removendo = aberta })
                Box(Modifier.weight(1f).fillMaxWidth().navigationBarsPadding().imePadding()) {
                    AndroidView({ central.palco }, Modifier.fillMaxSize())
                    aberta?.let { SobreAPagina(it, central) }
                }
            }
            AnimatedVisibility(
                aberta == null,
                enter = slideInHorizontally(tween(260)) { -it / 4 } + fadeIn(tween(200)),
                exit = slideOutHorizontally(tween(220)) { -it / 4 } + fadeOut(tween(160)),
            ) {
                val teclado = WindowInsets.isImeVisible
                Scaffold(
                    Modifier.imePadding(),
                    topBar = {
                        TopAppBar(title = { Text(if (aba == Aba.TODOS) "Mensagem para todos" else aba.titulo) }, actions = {
                            IconButton({ central.adicionarAgente() }, enabled = central.temPerfis) { Icon(painterResource(R.drawable.ic_mais), "Adicionar agente") }
                            MenuDeAjustes(central, atualizacao)
                        })
                    },
                    bottomBar = {
                        // Com o teclado aberto, o espaço é do campo de mensagem.
                        if (!teclado) NavigationBar {
                            Aba.entries.forEach { a ->
                                val n = if (a == Aba.APROVACOES) central.pendencias.size else 0
                                NavigationBarItem(aba == a, { aba = a }, label = { Text(a.titulo) }, icon = {
                                    BadgedBox({ if (n > 0) Badge { Text("$n") } }) { Icon(painterResource(a.icone), null) }
                                })
                            }
                        }
                    },
                ) { margem ->
                    Column(Modifier.padding(margem).consumeWindowInsets(margem).fillMaxSize()) {
                        AvisoDeVersao(atualizacao)
                        when {
                            !central.temPerfis -> Vazio("Este WebView não separa contas", "Atualize o Android System WebView na Play Store. Sem isso os logins se misturariam, então o app não abre contas.")
                            central.contas.isEmpty() -> Vazio(
                                "Seus agentes, um app só",
                                "Entre com uma conta do Muse por agente. O nome vem do próprio Muse, e cada login fica separado dos outros.\n\nApp não oficial. A Meta não oferece API para o Muse, e os termos dela restringem automação e pedem uma conta por pessoa.",
                                "Adicionar agente", circulos = true,
                            ) { central.adicionarAgente() }
                            else -> when (aba) {
                                Aba.AGENTES -> ListaDeAgentes(central, { ficha = it }, { removendo = it })
                                Aba.TODOS -> Disparo(central)
                                Aba.APROVACOES -> Aprovacoes(central)
                            }
                        }
                    }
                }
            }
        }
    }
    DialogosDeVersao(atualizacao)
    BackHandler(aberta != null) { central.abrirConta(null) }

    ficha?.let { c -> FichaDaConta(c, central.sessoes[c.id]?.avatar, { ficha = null }) { cor -> central.editar(c.id) { it.copy(cor = cor) } } }
    removendo?.let { c ->
        AlertDialog(
            { removendo = null }, title = { Text("Remover ${c.nome}?") },
            text = { Text("O login guardado neste celular será apagado. A conta na Meta não muda.") },
            confirmButton = { TextButton({ removendo = null; central.remover(c.id) }) { Text("Remover agente", color = MaterialTheme.colorScheme.error) } },
            dismissButton = { TextButton({ removendo = null }) { Text("Cancelar") } },
        )
    }
    central.aviso?.let { AlertDialog({ central.aviso = null }, text = { Text(it) }, confirmButton = { TextButton({ central.aviso = null }) { Text("OK") } }) }
    central.sessoes.values.firstOrNull { it.janelaExtra != null }?.let { JanelaExtra(it) }
}

@Composable
private fun MenuDeAjustes(central: Central, atualizacao: Atualizacao) {
    var aberto by remember { mutableStateOf(false) }
    Box {
        IconButton({ aberto = true }) { Icon(painterResource(R.drawable.ic_menu), "Ajustes") }
        DropdownMenu(aberto, { aberto = false }) {
            DropdownMenuItem({ Text("Ler status e pedidos") }, { central.leitura = !central.leitura }, trailingIcon = { Checkbox(central.leitura, null) })
            DropdownMenuItem({ Text("Buscar versão nova") }, { aberto = false; atualizacao.procurar(pedido = true) })
            DropdownMenuItem({ Text("Chave de atualização") }, { aberto = false; atualizacao.editarChave = true })
            DropdownMenuItem({ Text("Versão ${atualizacao.versao}") }, {}, enabled = false)
        }
    }
}

// ---------- Página de um agente ----------

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun BarraDoAgente(conta: Conta?, central: Central, editar: () -> Unit, remover: () -> Unit) {
    val sessao = conta?.let { central.sessoes[it.id] }
    var menu by remember { mutableStateOf(false) }
    val contexto = LocalContext.current
    val escopo = rememberCoroutineScope()
    TopAppBar(
        navigationIcon = { IconButton({ central.abrirConta(null) }) { Icon(painterResource(R.drawable.ic_voltar), "Voltar para os agentes") } },
        title = {
            if (conta != null && sessao != null) Row(verticalAlignment = Alignment.CenterVertically) {
                Avatar(conta, sessao.situacao, 40.dp, sessao.avatar)
                Spacer(Modifier.width(12.dp))
                Column {
                    Text(conta.nome, style = MaterialTheme.typography.titleMedium, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    Text(sessao.situacao.texto, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1)
                }
            }
        },
        actions = {
            IconButton({ menu = true }) { Icon(painterResource(R.drawable.ic_menu), "Mais opções") }
            DropdownMenu(menu, { menu = false }) {
                val item: @Composable (String, () -> Unit) -> Unit = { t, f -> DropdownMenuItem({ Text(t) }, { menu = false; f() }) }
                item("Início do Muse") { sessao?.irParaInicio() }
                item("Recarregar") { sessao?.recarregar() }
                item("Mudar cor") { editar() }
                item(if (conta?.pausada == true) "Retomar" else "Pausar") { conta?.let { c -> central.editar(c.id) { it.copy(pausada = !it.pausada) } } }
                item("Copiar diagnóstico da página") {
                    escopo.launch {
                        val texto = sessao?.diagnostico() ?: return@launch
                        contexto.getSystemService(ClipboardManager::class.java).setPrimaryClip(ClipData.newPlainText("Diagnóstico", texto))
                    }
                }
                item("Remover") { remover() }
            }
        },
    )
}

@Composable
private fun SobreAPagina(conta: Conta, central: Central) {
    val sessao = central.sessoes[conta.id] ?: return
    when (sessao.situacao) {
        Situacao.FALHA -> Surface(Modifier.fillMaxSize()) { Vazio("Sem conexão com o Muse", "Confira a internet e tente de novo.", "Tentar de novo") { sessao.irParaInicio() } }
        Situacao.PAUSADA -> Surface(Modifier.fillMaxSize()) {
            Vazio("Agente pausado neste celular", "A página está fechada para poupar memória. O login continua guardado.", "Retomar") { central.editar(conta.id) { it.copy(pausada = false) } }
        }
        else -> {}
    }
}

@Composable
private fun JanelaExtra(sessao: Sessao) {
    Dialog({ sessao.fecharJanelaExtra() }, DialogProperties(usePlatformDefaultWidth = false)) {
        Surface(Modifier.fillMaxSize().systemBarsPadding().imePadding(), shape = RoundedCornerShape(20.dp)) {
            Column {
                TextButton({ sessao.fecharJanelaExtra() }, Modifier.align(Alignment.End).padding(8.dp)) { Text("Fechar") }
                sessao.janelaExtra?.let { web -> AndroidView({ (web.parent as? ViewGroup)?.removeView(web); web }, Modifier.fillMaxSize()) }
            }
        }
    }
}

// ---------- Agentes ----------

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun ListaDeAgentes(central: Central, editar: (Conta) -> Unit, remover: (Conta) -> Unit) {
    LazyColumn(contentPadding = PaddingValues(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        items(central.contas, { it.id }) { conta ->
            val s = central.sessoes[conta.id] ?: return@items
            var menu by remember { mutableStateOf(false) }
            val forma = RoundedCornerShape(20.dp)
            Card(
                Modifier.fillMaxWidth().animateItem().clip(forma).combinedClickable(onLongClickLabel = "Opções do agente", onLongClick = { menu = true }) { central.abrirConta(conta.id) },
                shape = forma, border = if (s.pedidos.isNotEmpty()) BorderStroke(2.dp, Color(0xFFFF9500)) else null,
            ) {
                Row(Modifier.padding(16.dp), verticalAlignment = Alignment.CenterVertically) {
                    Avatar(conta, s.situacao, 56.dp, s.avatar)
                    Spacer(Modifier.width(14.dp))
                    Column(Modifier.weight(1f)) {
                        Text(conta.nome, style = MaterialTheme.typography.titleMedium, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        Text(s.situacao.texto, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                    if (s.pedidos.isNotEmpty()) Badge(Modifier.semantics { contentDescription = "${s.pedidos.size} pedidos de aprovação" }) { Text("${s.pedidos.size}", Modifier.padding(4.dp)) }
                }
                DropdownMenu(menu, { menu = false }) {
                    val item: @Composable (String, () -> Unit) -> Unit = { texto, f -> DropdownMenuItem({ Text(texto) }, { menu = false; f() }) }
                    item("Mudar cor") { editar(conta) }
                    item(if (conta.pausada) "Retomar" else "Pausar") { central.editar(conta.id) { it.copy(pausada = !it.pausada) } }
                    item("Mover para cima") { central.mover(conta.id, -1) }
                    item("Mover para baixo") { central.mover(conta.id, 1) }
                    item("Remover") { remover(conta) }
                }
            }
        }
    }
}

@Composable
private fun Avatar(conta: Conta, situacao: Situacao, lado: Dp, midia: File? = null) {
    val ponto by animateColorAsState(situacao.cor, label = "situação")
    val contexto = LocalContext.current
    val parado = remember { Settings.Global.getFloat(contexto.contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) == 0f }
    val tinta = if (situacao == Situacao.PAUSADA) Cor("grafite").tinta else conta.cor.tinta
    Box(Modifier.size(lado)) {
        Box(Modifier.fillMaxSize().background(tinta, CircleShape), Alignment.Center) {
            Text(conta.iniciais, color = Color.White, fontWeight = FontWeight.SemiBold, fontSize = (lado.value * 0.36f).sp)
            // O vídeo cobre as iniciais e deixa o anel com a cor do agente.
            if (midia != null) key(midia) {
                VideoEmLoop(midia, !parado && situacao != Situacao.PAUSADA, Modifier.fillMaxSize().padding(maxOf(2.dp, lado * 0.075f)).clip(CircleShape))
            }
        }
        val pulso = if (situacao == Situacao.TRABALHANDO && !parado) {
            rememberInfiniteTransition(label = "pulso").animateFloat(1f, 0.35f, infiniteRepeatable(tween(700), RepeatMode.Reverse), label = "pulso").value
        } else 1f
        Box(Modifier.align(Alignment.BottomEnd).size(lado * 0.3f).background(MaterialTheme.colorScheme.surface, CircleShape).padding(2.dp).background(ponto.copy(alpha = pulso), CircleShape))
    }
}

private class Tocador {
    var video: MediaPlayer? = null
    var tocar = true
    fun acertar() = video?.let { runCatching { if (tocar) it.start() else if (it.isPlaying) it.pause() } }
    fun soltar() {
        video?.release()
        video = null
    }
}

@Composable
private fun VideoEmLoop(arquivo: File, tocando: Boolean, modifier: Modifier) {
    val tocador = remember { Tocador() }
    AndroidView(
        { contexto ->
            TextureView(contexto).apply {
                isOpaque = false
                surfaceTextureListener = object : TextureView.SurfaceTextureListener {
                    override fun onSurfaceTextureAvailable(tela: SurfaceTexture, largura: Int, altura: Int) {
                        tocador.soltar()
                        // Se o aparelho não abrir o vídeo, ficam as iniciais por baixo.
                        runCatching {
                            tocador.video = MediaPlayer().apply {
                                setSurface(TelaDeVideo(tela))
                                setDataSource(arquivo.path)
                                isLooping = true
                                setVolume(0f, 0f)
                                setOnPreparedListener { it.seekTo(0); tocador.acertar() }
                                prepareAsync()
                            }
                        }
                    }
                    override fun onSurfaceTextureSizeChanged(tela: SurfaceTexture, largura: Int, altura: Int) {}
                    override fun onSurfaceTextureDestroyed(tela: SurfaceTexture): Boolean {
                        tocador.soltar()
                        return true
                    }
                    override fun onSurfaceTextureUpdated(tela: SurfaceTexture) {}
                }
            }
        },
        // O clique é da linha, não do vídeo.
        modifier.clearAndSetSemantics {},
        onRelease = { tocador.soltar() },
    ) {
        tocador.tocar = tocando
        tocador.acertar()
    }
}

// ---------- Todos ----------

@Composable
private fun Disparo(central: Central) {
    var texto by rememberSaveable { mutableStateOf("") }
    val escopo = rememberCoroutineScope()
    val n = central.destinatarios.size
    val pode = texto.isNotBlank() && n > 0 && !central.disparando
    fun mandar(apertar: Boolean) {
        val mensagem = texto
        escopo.launch {
            central.disparar(mensagem, apertar)
            // Só limpa se todos receberam; senão a pessoa perderia o texto.
            if (central.entregas.values.all { it.tom == Tom.CERTO } && texto == mensagem) texto = ""
            delay(8000)
            central.limparEntregas()
        }
    }
    Column {
        LazyColumn(Modifier.weight(1f), contentPadding = PaddingValues(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            items(central.contas, { it.id }) { conta ->
                val s = central.sessoes[conta.id] ?: return@items
                val dentro = conta.id !in central.foraDoDisparo && !conta.pausada
                val entrega = central.entregas[conta.id]
                Row(
                    Modifier.fillMaxWidth().clip(RoundedCornerShape(16.dp))
                        .toggleable(dentro, enabled = !conta.pausada && !central.disparando, role = Role.Checkbox) {
                            if (it) central.foraDoDisparo.remove(conta.id) else central.foraDoDisparo[conta.id] = Unit
                        }.padding(12.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Avatar(conta, s.situacao, 44.dp, s.avatar)
                    Spacer(Modifier.width(12.dp))
                    Column(Modifier.weight(1f)) {
                        Text(conta.nome, style = MaterialTheme.typography.titleMedium, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        Text(
                            entrega?.texto ?: s.situacao.texto, style = MaterialTheme.typography.bodyMedium,
                            color = if (entrega?.tom == Tom.ATENCAO) MaterialTheme.colorScheme.error else MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                    if (entrega?.tom == Tom.ANDAMENTO) CircularProgressIndicator(Modifier.size(24.dp), strokeWidth = 2.dp) else Checkbox(dentro, null)
                }
            }
        }
        Surface(tonalElevation = 3.dp, shape = RoundedCornerShape(topStart = 28.dp, topEnd = 28.dp)) {
            Column(Modifier.padding(16.dp)) {
                OutlinedTextField(
                    texto, { texto = it }, Modifier.fillMaxWidth(), shape = RoundedCornerShape(20.dp), maxLines = 6,
                    label = { Text(when (n) { 0 -> "Escolha ao menos um agente"; 1 -> "Mensagem para 1 agente"; else -> "Mensagem para $n agentes" }) },
                )
                Row(Modifier.fillMaxWidth().padding(top = 10.dp), Arrangement.End, Alignment.CenterVertically) {
                    TextButton({ mandar(false) }, enabled = pode) { Text("Só preencher") }
                    Spacer(Modifier.width(8.dp))
                    Button({ mandar(true) }, enabled = pode) { Text("Enviar") }
                }
            }
        }
    }
}

// ---------- Aprovações ----------

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun Aprovacoes(central: Central) {
    val lista = central.pendencias
    if (lista.isEmpty()) {
        val cegos = central.contas.filter { central.sessoes[it.id]?.situacao !in setOf(Situacao.PRONTO, Situacao.TRABALHANDO) }
        Vazio(
            "Nenhum pedido encontrado",
            if (cegos.isEmpty()) "Li a conversa aberta de cada agente. Pedidos em outras conversas do Muse não aparecem aqui."
            else "Não consigo ler agora: ${cegos.joinToString { it.nome }}. Abra o agente para conferir.",
        )
        return
    }
    val escopo = rememberCoroutineScope()
    LazyColumn(contentPadding = PaddingValues(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        items(lista, { it.id }) { item ->
            var ocupado by remember { mutableStateOf(false) }
            var erro by remember { mutableStateOf<String?>(null) }
            OutlinedCard(Modifier.fillMaxWidth().animateItem(), shape = RoundedCornerShape(24.dp)) {
                Column(Modifier.padding(18.dp), Arrangement.spacedBy(10.dp)) {
                    Row(Modifier.clickable { central.abrirConta(item.conta.id) }, verticalAlignment = Alignment.CenterVertically) {
                        Avatar(item.conta, item.sessao.situacao, 36.dp, item.sessao.avatar)
                        Spacer(Modifier.width(10.dp))
                        Column(Modifier.weight(1f)) {
                            Text(item.conta.nome, style = MaterialTheme.typography.titleSmall)
                            item.sessao.vistoEm[item.pedido.id]?.let { Haquanto(it) }
                        }
                        Text("Ver na conversa", color = MaterialTheme.colorScheme.primary, style = MaterialTheme.typography.labelLarge, modifier = Modifier.padding(vertical = 12.dp))
                    }
                    Text(item.pedido.titulo, style = MaterialTheme.typography.titleLarge)
                    if (item.pedido.texto.isNotEmpty()) Text(item.pedido.texto, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    if (item.pedido.cortado) Text("O texto continua na conversa.", color = MaterialTheme.colorScheme.error)
                    erro?.let { Text(it, color = MaterialTheme.colorScheme.error) }
                    if (item.pedido.ambiguo) Text("Há pedidos iguais. Responda na conversa.", color = MaterialTheme.colorScheme.onSurfaceVariant)
                    else FlowRow(Modifier.fillMaxWidth(), Arrangement.spacedBy(8.dp, Alignment.End)) {
                        item.pedido.opcoes.sortedBy { (if (it.aprova) 2 else 0) + (if (it.sempre) 0 else 1) }.forEach { o ->
                            val apertar = {
                                ocupado = true
                                escopo.launch { erro = item.sessao.decidir(item.pedido, o); ocupado = false }
                                Unit
                            }
                            val livre = !ocupado && o.ligado
                            if (o.aprova && !o.sempre) Button(apertar, enabled = livre) { Text(o.rotulo) } else OutlinedButton(apertar, enabled = livre) { Text(o.rotulo) }
                        }
                    }
                }
            }
        }
    }
}

// ---------- Versão nova ----------

@Composable
private fun AvisoDeVersao(a: Atualizacao) {
    val nova = a.nova
    if (nova == null && !a.convidar) return
    Card(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 8.dp), shape = RoundedCornerShape(20.dp)) {
        Column(Modifier.padding(16.dp)) {
            Text(if (nova != null) "Versão ${nova.versao} disponível" else "Receba aviso de versão nova", style = MaterialTheme.typography.titleMedium)
            Text(
                if (nova != null) "Você usa a ${a.versao}." else "O repositório é privado: falta uma chave de leitura, criada uma vez.",
                style = MaterialTheme.typography.bodyMedium,
            )
            Row(Modifier.fillMaxWidth(), Arrangement.End) {
                if (nova != null) Button(a::atualizar) { Text("Atualizar") } else {
                    TextButton(a::dispensar) { Text("Agora não") }
                    TextButton({ a.editarChave = true }) { Text("Ativar") }
                }
            }
        }
    }
}

@Composable
private fun DialogosDeVersao(a: Atualizacao) {
    val contexto = LocalContext.current
    a.andamento?.let { AlertDialog({}, confirmButton = {}, text = { Row(verticalAlignment = Alignment.CenterVertically) { CircularProgressIndicator(Modifier.size(24.dp)); Spacer(Modifier.width(16.dp)); Text(it) } }) }
    a.nova?.takeIf { a.perguntando && a.andamento == null }?.let { n ->
        AlertDialog(
            { a.perguntando = false }, title = { Text("Versão ${n.versao} disponível") },
            text = { Text("Você usa a ${a.versao}. Os logins continuam. O Android vai pedir sua confirmação para instalar e fechar o app.") },
            confirmButton = { TextButton(a::atualizar) { Text("Atualizar") } },
            dismissButton = { TextButton({ a.perguntando = false }) { Text("Depois") } },
        )
    }
    if (a.editarChave) {
        var texto by remember { mutableStateOf("") }
        AlertDialog(
            { a.editarChave = false }, title = { Text("Chave de atualização") },
            text = {
                Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    Text("No GitHub, crie um \"fine-grained token\" só para o repositório central-muse, com Contents: Read-only. Cole aqui. Ele fica cifrado neste celular.")
                    TextButton({ runCatching { contexto.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("https://github.com/settings/personal-access-tokens/new"))) } }) { Text("Abrir o GitHub") }
                    OutlinedTextField(texto, { texto = it }, Modifier.fillMaxWidth(), label = { Text("github_pat_…") }, singleLine = true, visualTransformation = PasswordVisualTransformation())
                    if (a.temChave) TextButton({ a.guardarChave(""); a.editarChave = false }) { Text("Apagar a chave guardada", color = MaterialTheme.colorScheme.error) }
                }
            },
            confirmButton = { TextButton({ a.editarChave = false; a.guardarChave(texto) }, enabled = texto.isNotBlank()) { Text("Salvar") } },
            dismissButton = { TextButton({ a.editarChave = false }) { Text("Cancelar") } },
        )
    }
    a.aviso?.let { AlertDialog({ a.aviso = null }, text = { Text(it) }, confirmButton = { TextButton({ a.aviso = null }) { Text("OK") } }) }
}

// ---------- Peças ----------

@Composable
private fun Haquanto(desde: Long) {
    var agora by remember { mutableLongStateOf(System.currentTimeMillis()) }
    LaunchedEffect(desde) { while (true) { delay(1000); agora = System.currentTimeMillis() } }
    val s = ((agora - desde) / 1000).coerceAtLeast(0)
    Text(if (s < 60) "há $s s" else "há ${s / 60} min", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
}

@Composable
private fun Vazio(titulo: String, texto: String, acao: String? = null, circulos: Boolean = false, fazer: () -> Unit = {}) {
    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(32.dp), Arrangement.Center, Alignment.CenterHorizontally) {
        if (circulos) Row(Modifier.padding(bottom = 24.dp), Arrangement.spacedBy((-18).dp)) {
            listOf("azul", "laranja", "verde").forEach {
                Box(Modifier.size(72.dp).background(MaterialTheme.colorScheme.background, CircleShape).padding(4.dp).background(Cor(it).tinta, CircleShape))
            }
        }
        Text(titulo, style = MaterialTheme.typography.headlineMedium, textAlign = TextAlign.Center)
        Spacer(Modifier.height(12.dp))
        Text(texto, textAlign = TextAlign.Center, color = MaterialTheme.colorScheme.onSurfaceVariant)
        if (acao != null) Button(fazer, Modifier.padding(top = 24.dp)) { Text(acao) }
    }
}

/** O nome vem do Muse; aqui só se escolhe a cor. */
@Composable
private fun FichaDaConta(conta: Conta, midia: File?, fechar: () -> Unit, salvar: (Cor) -> Unit) {
    var cor by remember { mutableStateOf(conta.cor) }
    AlertDialog(
        fechar,
        title = { Text(conta.nome) },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(16.dp)) {
                Box(Modifier.align(Alignment.CenterHorizontally)) { Avatar(conta.copy(cor = cor), Situacao.PRONTO, 72.dp, midia) }
                EscolhaDeCor(cor) { cor = it }
            }
        },
        confirmButton = { TextButton({ salvar(cor); fechar() }) { Text("Salvar") } },
        dismissButton = { TextButton(fechar) { Text("Cancelar") } },
    )
}

/** As 24 cores do Mac e qualquer outra, por matiz, saturação e brilho ou pelo código. */
@Composable
private fun EscolhaDeCor(cor: Cor, escolher: (Cor) -> Unit) {
    var livre by remember { mutableStateOf(cor.livre) }
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Cor.entries.chunked(6).forEach { linha ->
            Row(Modifier.fillMaxWidth()) {
                linha.forEach { c ->
                    Box(
                        Modifier.weight(1f).aspectRatio(1f).selectable(c == cor, role = Role.RadioButton) { livre = false; escolher(c) }
                            .semantics { contentDescription = c.rotulo }.padding(5.dp).background(c.tinta, CircleShape),
                        Alignment.Center,
                    ) { if (c == cor) Icon(painterResource(R.drawable.ic_certo), null, tint = Color.White) }
                }
            }
        }
        TextButton({ livre = !livre }) { Text(if (cor.livre) "Cor própria ${cor.id}" else "Outra cor") }
        if (livre) {
            val hsv = remember { FloatArray(3).also { AndroidColor.colorToHSV(cor.tinta.toArgb(), it) } }
            var h by remember { mutableFloatStateOf(hsv[0]) }
            var s by remember { mutableFloatStateOf(hsv[1]) }
            var v by remember { mutableFloatStateOf(hsv[2]) }
            var codigo by remember { mutableStateOf(if (cor.livre) cor.id else "") }
            fun aplicar() {
                codigo = "#%06X".format(AndroidColor.HSVToColor(floatArrayOf(h, s, v)) and 0xFFFFFF)
                escolher(Cor(codigo))
            }
            listOf("Matiz", "Saturação", "Brilho").forEachIndexed { i, rotulo ->
                Text(rotulo, style = MaterialTheme.typography.labelMedium)
                when (i) {
                    0 -> Slider(h, { h = it; aplicar() }, Modifier.semantics { contentDescription = rotulo }, valueRange = 0f..360f)
                    1 -> Slider(s, { s = it; aplicar() }, Modifier.semantics { contentDescription = rotulo })
                    else -> Slider(v, { v = it; aplicar() }, Modifier.semantics { contentDescription = rotulo })
                }
            }
            OutlinedTextField(
                codigo,
                {
                    codigo = it.uppercase().take(7)
                    if (Regex("#[0-9A-F]{6}").matches(codigo)) {
                        escolher(Cor(codigo))
                        val novo = FloatArray(3).also { a -> AndroidColor.colorToHSV(Cor(codigo).tinta.toArgb(), a) }
                        h = novo[0]; s = novo[1]; v = novo[2]
                    }
                },
                label = { Text("Código #RRGGBB") }, singleLine = true,
            )
        }
    }
}
