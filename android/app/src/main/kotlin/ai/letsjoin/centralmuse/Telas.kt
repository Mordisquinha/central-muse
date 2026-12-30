package ai.letsjoin.centralmuse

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
fun Raiz(central: Central, abrirSeletor: (Intent, ValueCallback<Array<Uri>>) -> Unit) {
    var aba by rememberSaveable { mutableStateOf(Aba.AGENTES) }
    var ficha by remember { mutableStateOf<Conta?>(null) }
    var criando by remember { mutableStateOf(false) }
    var removendo by remember { mutableStateOf<Conta?>(null) }
    val aberta = central.contas.firstOrNull { it.id == central.aberta }
    central.sessoes.values.forEach { it.escolherArquivo = abrirSeletor }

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
                            IconButton({ criando = true }, enabled = central.temPerfis) { Icon(painterResource(R.drawable.ic_mais), "Adicionar agente") }
                            MenuDeAjustes(central)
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
                    Box(Modifier.padding(margem).consumeWindowInsets(margem).fillMaxSize()) {
                        when {
                            !central.temPerfis -> Vazio("Este WebView não separa contas", "Atualize o Android System WebView na Play Store. Sem isso os logins se misturariam, então o app não abre contas.")
                            central.contas.isEmpty() -> Vazio(
                                "Seus agentes, um app só",
                                "Adicione uma conta do Muse por agente. Cada uma fica com o próprio login, separada das outras.\n\nApp não oficial. A Meta não oferece API para o Muse, e os termos dela restringem automação e pedem uma conta por pessoa.",
                                "Adicionar agente",
                            ) { criando = true }
                            else -> when (aba) {
                                Aba.AGENTES -> ListaDeAgentes(central)
                                Aba.TODOS -> Disparo(central)
                                Aba.APROVACOES -> Aprovacoes(central)
                            }
                        }
                    }
                }
            }
        }
    }
    BackHandler(aberta != null) { central.abrirConta(null) }

    if (criando) FichaDaConta(null, central.contas.size, { criando = false }) { nome, cor -> central.abrirConta(central.adicionar(nome, cor).id) }
    ficha?.let { c -> FichaDaConta(c, 0, { ficha = null }) { nome, cor -> central.editar(c.id) { it.copy(nome = nome, cor = cor) } } }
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
private fun MenuDeAjustes(central: Central) {
    var aberto by remember { mutableStateOf(false) }
    Box {
        IconButton({ aberto = true }) { Icon(painterResource(R.drawable.ic_menu), "Ajustes") }
        DropdownMenu(aberto, { aberto = false }) {
            DropdownMenuItem({ Text("Ler status e pedidos") }, { central.leitura = !central.leitura }, trailingIcon = { Checkbox(central.leitura, null) })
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
                Avatar(conta, sessao.situacao, 36.dp)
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
                item("Editar") { editar() }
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

@Composable
private fun ListaDeAgentes(central: Central) {
    LazyColumn(contentPadding = PaddingValues(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        items(central.contas, { it.id }) { conta ->
            val s = central.sessoes[conta.id] ?: return@items
            Card({ central.abrirConta(conta.id) }, Modifier.fillMaxWidth().animateItem(), shape = RoundedCornerShape(20.dp)) {
                Row(Modifier.padding(16.dp), verticalAlignment = Alignment.CenterVertically) {
                    Avatar(conta, s.situacao, 48.dp)
                    Spacer(Modifier.width(14.dp))
                    Column(Modifier.weight(1f)) {
                        Text(conta.nome, style = MaterialTheme.typography.titleMedium, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        Text(s.situacao.texto, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                    if (s.pedidos.isNotEmpty()) Badge(Modifier.semantics { contentDescription = "${s.pedidos.size} pedidos de aprovação" }) { Text("${s.pedidos.size}", Modifier.padding(4.dp)) }
                }
            }
        }
    }
}

@Composable
private fun Avatar(conta: Conta, situacao: Situacao, lado: Dp) {
    val ponto by animateColorAsState(situacao.cor, label = "situação")
    Box(Modifier.size(lado)) {
        Box(Modifier.fillMaxSize().background(if (situacao == Situacao.PAUSADA) Cor.GRAFITE.tinta else conta.cor.tinta, CircleShape), Alignment.Center) {
            Text(conta.iniciais, color = Color.White, fontWeight = FontWeight.SemiBold, fontSize = (lado.value * 0.36f).sp)
        }
        Box(Modifier.align(Alignment.BottomEnd).size(lado * 0.32f).background(MaterialTheme.colorScheme.surface, CircleShape).padding(2.dp).background(ponto, CircleShape))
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
                    Avatar(conta, s.situacao, 40.dp)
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
                        Avatar(item.conta, item.sessao.situacao, 32.dp)
                        Spacer(Modifier.width(10.dp))
                        Text(item.conta.nome, Modifier.weight(1f), style = MaterialTheme.typography.titleSmall)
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

// ---------- Peças ----------

@Composable
private fun Vazio(titulo: String, texto: String, acao: String? = null, fazer: () -> Unit = {}) {
    Column(Modifier.fillMaxSize().padding(32.dp), Arrangement.Center, Alignment.CenterHorizontally) {
        Text(titulo, style = MaterialTheme.typography.headlineMedium, textAlign = TextAlign.Center)
        Spacer(Modifier.height(12.dp))
        Text(texto, textAlign = TextAlign.Center, color = MaterialTheme.colorScheme.onSurfaceVariant)
        if (acao != null) Button(fazer, Modifier.padding(top = 24.dp)) { Text(acao) }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun FichaDaConta(conta: Conta?, quantas: Int, fechar: () -> Unit, salvar: (String, Cor) -> Unit) {
    var nome by remember { mutableStateOf(conta?.nome ?: "") }
    var cor by remember { mutableStateOf(conta?.cor ?: Cor.entries[quantas % Cor.entries.size]) }
    AlertDialog(
        fechar,
        title = { Text(if (conta == null) "Adicionar agente" else "Editar agente") },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
                OutlinedTextField(nome, { nome = it }, Modifier.fillMaxWidth(), label = { Text("Nome do agente") }, singleLine = true)
                FlowRow(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                    Cor.entries.forEach { c ->
                        Box(
                            Modifier.size(48.dp).clip(CircleShape).selectable(c == cor, role = Role.RadioButton) { cor = c }.semantics { contentDescription = c.rotulo }.padding(8.dp)
                                .background(c.tinta, CircleShape),
                            Alignment.Center,
                        ) { if (c == cor) Icon(painterResource(R.drawable.ic_certo), null, tint = Color.White) }
                    }
                }
                if (conta == null) Text("Em seguida você entra na página oficial do Muse. Este app não vê nem guarda sua senha.")
            }
        },
        confirmButton = { TextButton({ salvar(nome.trim(), cor); fechar() }, enabled = nome.isNotBlank()) { Text(if (conta == null) "Continuar" else "Salvar") } },
        dismissButton = { TextButton(fechar) { Text("Cancelar") } },
    )
}
