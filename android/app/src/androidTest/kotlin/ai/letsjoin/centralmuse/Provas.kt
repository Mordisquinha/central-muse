package ai.letsjoin.centralmuse

import android.content.Intent
import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import androidx.webkit.ProfileStore
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withContext
import org.json.JSONTokener
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

/** Contra a página de ensaio local. A última prova só ABRE a página pública do Muse, sem tocar em nada. */
@RunWith(AndroidJUnit4::class)
class Provas {
    private val base = "http://10.0.2.2:18080/index.html"

    private fun com(consulta: String, contas: Int = 1, inicio: String = "$base?$consulta", bloco: suspend (Central) -> Unit) {
        val alvo = InstrumentationRegistry.getInstrumentation().targetContext
        val pedido = Intent(alvo, Ensaio::class.java).putExtra("inicio", inicio).putExtra("contas", contas)
        ActivityScenario.launch<Ensaio>(pedido).use { cena ->
            lateinit var central: Central
            cena.onActivity { central = it.central }
            runBlocking(Dispatchers.Main) {
                central.sessoes.values.forEach { pronta(it) }
                bloco(central)
                central.contas.toList().forEach { central.remover(it.id) }
            }
        }
    }

    private suspend fun pronta(s: Sessao) {
        for (i in 0 until 100) {
            delay(100)
            s.ler()
            if (s.situacao !in setOf(Situacao.CARREGANDO, Situacao.DESCONHECIDA)) return
        }
    }

    private suspend fun js(s: Sessao, codigo: String) = JSONTokener(s.avaliar(codigo)!!).nextValue().toString()
    private suspend fun registro(s: Sessao) = js(s, "registro.join(' ; ')")
    private val Central.primeira get() = sessoes[contas.first().id]!!
    private fun palavras(t: String) = t.split(Regex("\\s+")).filter { it.isNotEmpty() }

    private suspend fun enviaInteiro(c: Central) {
        val texto = "Olá, agente!\nSegunda linha com \"aspas\", `crase` \${x} e 🎉"
        assertEquals(Situacao.PRONTO, c.primeira.situacao)
        assertEquals(Sessao.ENVIADO, c.primeira.entregar(texto, true).texto)
        assertEquals(palavras("enviou: $texto"), palavras(registro(c.primeira)))
    }

    @Test fun enviaUmaVezEmTextarea() = com("campo=textarea") { enviaInteiro(it) }
    @Test fun enviaUmaVezEmCampoEditavel() = com("campo=editavel") { enviaInteiro(it) }

    @Test fun soPreencherNaoEnvia() = com("campo=textarea") {
        assertEquals(Tom.CERTO, it.primeira.entregar("só preencher", false).tom)
        assertEquals("", registro(it.primeira))
    }

    @Test fun rascunhoEPreservado() = com("rascunho") {
        assertEquals(Tom.ATENCAO, it.primeira.entregar("novo", true).tom)
        assertEquals("texto que eu já tinha escrito", js(it.primeira, "document.querySelector('form textarea').value"))
        assertEquals("", registro(it.primeira))
    }

    @Test fun semConfirmacaoNaoRepete() = com("emperra") {
        assertEquals(Tom.ATENCAO, it.primeira.entregar("oi", true).tom)
        assertEquals("enviou: oi", registro(it.primeira))
    }

    @Test fun aprovaSoOPedidoCerto() = com("pedidos&iscas") { c ->
        val s = c.primeira
        assertEquals(listOf("Enviar e-mail para fornecedor", "Comprar passagem de teste"), s.pedidos.map { it.titulo })
        assertEquals("ler nunca aperta nada", "", registro(s))
        val pedido = s.pedidos.first()
        val uma = pedido.opcoes.first { it.rotulo == "Permitir uma vez" }
        assertNull(s.decidir(pedido, uma))
        assertEquals("Permitir uma vez: Enviar e-mail para fornecedor", registro(s))
        assertNotNull("segundo toque é recusado", s.decidir(pedido, uma))
    }

    @Test fun pedidoQueMudouNaoEAprovado() = com("pedidos") {
        val pedido = it.primeira.pedidos.first()
        js(it.primeira, "document.querySelector('.c p').textContent = 'Assunto: OUTRO'")
        assertNotNull(it.primeira.decidir(pedido, pedido.opcoes.first()))
        assertEquals("", registro(it.primeira))
    }

    @Test fun pedidosIguaisNaoSaoApertados() = com("iguais") {
        val p = it.primeira.pedidos
        assertTrue(p.size == 2 && p.all { x -> x.ambiguo })
        assertNotNull(it.primeira.decidir(p.first(), p.first().opcoes.first()))
        assertEquals("", registro(it.primeira))
    }

    @Test fun loginNaoVazaEContinuaDepoisDeFechar() = com("entrar", contas = 2) { c ->
        val (a, b) = c.contas.map { c.sessoes[it.id]!! }
        assertEquals(Situacao.ENTRAR, a.situacao)
        assertTrue(a.pedidos.isEmpty())
        js(a, "document.cookie='sessao=1; max-age=86400'; localStorage.x='a'; 1")
        assertEquals("vazio", js(b, "localStorage.x ?? 'vazio'"))
        ProfileStore.getInstance().getProfile(Sessao.perfil(a.id))!!.cookieManager.flush()
        c.contas.toList().forEach { conta -> c.editar(conta.id) { it.copy(pausada = true) }; c.editar(conta.id) { it.copy(pausada = false) } }
        pronta(a); pronta(b)
        assertEquals("a conta A continua logada", Situacao.PRONTO, a.situacao)
        assertEquals("a conta B não herdou o login", Situacao.ENTRAR, b.situacao)
        assertEquals("a", js(a, "localStorage.x ?? 'vazio'"))
    }

    @Test fun oitoContasEDisparoParaTres() = com("pedidos", contas = 8) { c ->
        assertTrue(c.sessoes.values.all { it.situacao == Situacao.PRONTO })
        assertEquals(16, c.pendencias.size)
        c.contas.drop(3).forEach { c.foraDoDisparo[it.id] = Unit }
        c.disparar("mensagem de ensaio", true)
        assertEquals(3, c.entregas.values.count { it.texto == Sessao.ENVIADO })
        assertEquals(3, c.sessoes.values.count { registro(it) == "enviou: mensagem de ensaio" })
    }

    @Test fun agentesForaDaTelaContinuamVisiveisParaAPagina() = com("pedidos", contas = 3) { c ->
        c.sessoes.values.forEach { assertEquals("visible", js(it, "document.visibilityState")) }
        c.abrirConta(c.contas[1].id)
        delay(500)
        c.sessoes.values.forEach { assertEquals("visible", js(it, "document.visibilityState")) }
    }

    @Test fun nomeEAvatarVemDaPagina() = com("avatar&nome=Lasanha") { c ->
        delay(600)
        c.primeira.ler()
        c.adotarNomes()
        assertEquals("Lasanha", c.contas.first().nome)
        assertEquals("avatar-de-ensaio-1", c.primeira.avatar!!.readText())
        js(c.primeira, "trocarAvatar('avatar-de-ensaio-2'); 1")
        c.primeira.ler()
        assertEquals("avatar-de-ensaio-2", c.primeira.avatar!!.readText())
    }

    @Test fun coresDoMacEAsAntigas() {
        assertEquals(24, Cor.entries.size)
        assertEquals("Verde", Cor.de("VERDE").rotulo)
        assertEquals("Cor própria", Cor.de("#12ab9f").rotulo)
        assertEquals(androidx.compose.ui.graphics.Color(0xFF12AB9F), Cor.de("#12ab9f").tinta)
    }

    @Test fun versaoMaiorEMaior() {
        assertTrue(Atualizacao.maior("1.10", "1.9") && Atualizacao.maior("1.1", "1.0.9"))
        assertTrue(!Atualizacao.maior("1.1", "1.1") && !Atualizacao.maior("1.0", "1.1"))
    }

    @Test fun paginaPublicaDoMuseAbre() = runBlocking<Unit>(Dispatchers.Main) {
        val instrumentacao = InstrumentationRegistry.getInstrumentation()
        val cena = withContext(Dispatchers.IO) { ActivityScenario.launch<Ensaio>(Intent(instrumentacao.targetContext, Ensaio::class.java)) }
        lateinit var tela: Ensaio
        withContext(Dispatchers.IO) { cena.onActivity { tela = it } }
        val s = Sessao("prova-publica", tela, Endereco.MUSE) { tela.central.palco.addView(it) }
        s.abrir()
        for (i in 0 until 60) { if (s.situacao == Situacao.ENTRAR) break; delay(500); s.ler() }
        assertEquals("endereço: ${s.pagina?.url}", Situacao.ENTRAR, s.situacao)
        s.pausar()
        withContext(Dispatchers.IO) { cena.close() }
    }
}
