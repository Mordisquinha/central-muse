package ai.letsjoin.centralmuse

import android.content.Context
import android.net.Uri
import android.util.AtomicFile
import androidx.compose.ui.graphics.Color
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.util.UUID

/** Até o Muse dizer o nome do agente. */
const val SEM_NOME = "Novo agente"

/** Uma conta do Muse. Guarda só apelido e cor: o login fica no perfil web isolado da conta. */
data class Conta(val id: String = UUID.randomUUID().toString(), val nome: String, val cor: Cor, val pausada: Boolean = false) {
    val iniciais: String get() = nome.split(" ").filter { it.isNotEmpty() }.take(2).joinToString("") { it.first().uppercase() }.ifEmpty { "?" }
}

/** Cor de um agente: um nome da paleta ou qualquer cor em "#RRGGBB". Os nomes são os mesmos do app de Mac. */
data class Cor(val id: String) {
    val livre get() = id.startsWith("#")
    val rotulo get() = tabela.firstOrNull { it.first == id }?.second ?: "Cor própria"
    val tinta: Color get() = tabela.firstOrNull { it.first == id }?.third?.let { Color(it) }
        ?: id.removePrefix("#").toLongOrNull(16)?.takeIf { livre }?.let { Color(0xFF000000 or it) } ?: Color(0xFF8E8E93)

    companion object {
        /** A versão 1.0 gravava os oito primeiros nomes em maiúsculas. */
        fun de(salvo: String) = Cor(if (salvo.startsWith("#")) salvo.uppercase() else salvo.lowercase())

        private val tabela = listOf(
            Triple("azul", "Azul", 0xFF007AFF), Triple("verde", "Verde", 0xFF34C759), Triple("laranja", "Laranja", 0xFFFF9500), Triple("rosa", "Rosa", 0xFFFF2D55),
            Triple("ciano", "Ciano", 0xFF32ADE6), Triple("amarelo", "Amarelo", 0xFFFFCC00), Triple("vermelho", "Vermelho", 0xFFFF3B30), Triple("grafite", "Grafite", 0xFF8E8E93),
            Triple("roxo", "Roxo", 0xFFAF52DE), Triple("indigo", "Índigo", 0xFF5856D6), Triple("menta", "Menta", 0xFF00C7BE), Triple("petroleo", "Petróleo", 0xFF30B0C7),
            Triple("marrom", "Marrom", 0xFFA2845E), Triple("coral", "Coral", 0xFFFF6F61), Triple("lima", "Lima", 0xFF9BC53D), Triple("oliva", "Oliva", 0xFF7A8B3A),
            Triple("vinho", "Vinho", 0xFF8E2344), Triple("magenta", "Magenta", 0xFFD81B9A), Triple("lavanda", "Lavanda", 0xFF9D8DF1), Triple("ceu", "Céu", 0xFF6CB8F0),
            Triple("marinho", "Marinho", 0xFF24477F), Triple("floresta", "Floresta", 0xFF1F6B45), Triple("dourado", "Dourado", 0xFFC2922E), Triple("areia", "Areia", 0xFFBFA27A),
        )
        val entries = tabela.map { Cor(it.first) }
    }
}

enum class Situacao(val texto: String, val cor: Color) {
    CARREGANDO("Abrindo", Color(0xFF9AA0A6)), ENTRAR("Precisa entrar", Color(0xFFFF9F0A)), PRONTO("Pronto", Color(0xFF30D158)),
    TRABALHANDO("Trabalhando", Color(0xFF0A84FF)), DESCONHECIDA("Conversa não reconhecida", Color(0xFFFF9F0A)),
    FORA_DO_MUSE("Em página de login ou externa", Color(0xFFFF9F0A)), PAUSADA("Pausado", Color(0xFF9AA0A6)), FALHA("Sem conexão", Color(0xFFFF453A)),
}

data class Opcao(val rotulo: String, val aprova: Boolean, val sempre: Boolean, val ligado: Boolean)

data class Pedido(val id: String, val titulo: String, val texto: String, val cortado: Boolean, val ambiguo: Boolean, val opcoes: List<Opcao>)

data class Leitura(val situacao: String, val pedidos: List<Pedido>, val avatar: String? = null, val nome: String? = null) {
    companion object {
        fun de(json: String): Leitura {
            val o = JSONObject(json)
            return Leitura(o.getString("situacao"), o.getJSONArray("pedidos").objetos().map { p ->
                Pedido(
                    p.getString("id"), p.getString("titulo"), p.getString("texto"), p.getBoolean("cortado"), p.getBoolean("ambiguo"),
                    p.getJSONArray("opcoes").objetos().map { Opcao(it.getString("rotulo"), it.getString("tipo") == "aprovar", it.getBoolean("sempre"), it.getBoolean("ligado")) },
                )
            }, if (o.isNull("avatar")) null else o.getString("avatar"), if (o.isNull("nome")) null else o.getString("nome"))
        }
    }
}

enum class Tom { ANDAMENTO, CERTO, ATENCAO }

data class Entrega(val texto: String, val tom: Tom)

/** Onde a ponte pode agir. Em login e sites externos ela não é carregada. */
class Endereco(val inicio: String, val hospedes: Set<String>) {
    fun permitePonte(url: String?): Boolean {
        val u = Uri.parse(url ?: return false)
        return u.scheme == Uri.parse(inicio).scheme && u.host?.lowercase() in hospedes
    }

    companion object {
        val MUSE = Endereco("https://muse.ai/", setOf("muse.ai", "www.muse.ai", "agent.meta.ai"))
    }
}

/** Lista de contas em disco. Sem segredos dentro. */
class LivroDeContas(contexto: Context, nome: String = "contas.json") {
    private val arquivo = AtomicFile(File(contexto.filesDir, nome))

    fun ler(): List<Conta> {
        if (!arquivo.baseFile.exists()) return emptyList()
        return JSONArray(String(arquivo.readFully())).objetos().map {
            Conta(it.getString("id"), it.getString("nome"), Cor.de(it.getString("cor")), it.getBoolean("pausada"))
        }
    }

    fun gravar(contas: List<Conta>) {
        val json = JSONArray(contas.map { JSONObject().put("id", it.id).put("nome", it.nome).put("cor", it.cor.id).put("pausada", it.pausada) })
        val saida = arquivo.startWrite()
        try {
            saida.write(json.toString().toByteArray())
            arquivo.finishWrite(saida)
        } catch (e: Exception) {
            arquivo.failWrite(saida)
            throw e
        }
    }
}

fun JSONArray.objetos() = (0 until length()).map(::getJSONObject)
