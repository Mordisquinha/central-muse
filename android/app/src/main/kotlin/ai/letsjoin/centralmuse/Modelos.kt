package ai.letsjoin.centralmuse

import android.content.Context
import android.net.Uri
import android.util.AtomicFile
import androidx.compose.ui.graphics.Color
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.util.UUID

/** Uma conta do Muse. Guarda só apelido e cor: o login fica no perfil web isolado da conta. */
data class Conta(val id: String = UUID.randomUUID().toString(), val nome: String, val cor: Cor, val pausada: Boolean = false) {
    val iniciais get() = nome.split(" ").filter { it.isNotEmpty() }.take(2).joinToString("") { it.first().uppercase() }.ifEmpty { "?" }
}

enum class Cor(val rotulo: String, val tinta: Color) {
    AZUL("Azul", Color(0xFF0A6CFF)), VERDE("Verde", Color(0xFF1E8E3E)), LARANJA("Laranja", Color(0xFFC85A00)), ROSA("Rosa", Color(0xFFD6336C)),
    CIANO("Ciano", Color(0xFF00809D)), AMARELO("Amarelo", Color(0xFF8A6D00)), VERMELHO("Vermelho", Color(0xFFC62828)), GRAFITE("Grafite", Color(0xFF5F6368)),
}

enum class Situacao(val texto: String, val cor: Color) {
    CARREGANDO("Abrindo", Color(0xFF9AA0A6)), ENTRAR("Precisa entrar", Color(0xFFFF9F0A)), PRONTO("Pronto", Color(0xFF30D158)),
    TRABALHANDO("Trabalhando", Color(0xFF0A84FF)), DESCONHECIDA("Conversa não reconhecida", Color(0xFFFF9F0A)),
    FORA_DO_MUSE("Em página de login ou externa", Color(0xFFFF9F0A)), PAUSADA("Pausado", Color(0xFF9AA0A6)), FALHA("Sem conexão", Color(0xFFFF453A)),
}

data class Opcao(val rotulo: String, val aprova: Boolean, val sempre: Boolean, val ligado: Boolean)

data class Pedido(val id: String, val titulo: String, val texto: String, val cortado: Boolean, val ambiguo: Boolean, val opcoes: List<Opcao>)

data class Leitura(val situacao: String, val pedidos: List<Pedido>) {
    companion object {
        fun de(json: String): Leitura {
            val o = JSONObject(json)
            return Leitura(o.getString("situacao"), o.getJSONArray("pedidos").objetos().map { p ->
                Pedido(
                    p.getString("id"), p.getString("titulo"), p.getString("texto"), p.getBoolean("cortado"), p.getBoolean("ambiguo"),
                    p.getJSONArray("opcoes").objetos().map { Opcao(it.getString("rotulo"), it.getString("tipo") == "aprovar", it.getBoolean("sempre"), it.getBoolean("ligado")) },
                )
            })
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
            Conta(it.getString("id"), it.getString("nome"), Cor.valueOf(it.getString("cor")), it.getBoolean("pausada"))
        }
    }

    fun gravar(contas: List<Conta>) {
        val json = JSONArray(contas.map { JSONObject().put("id", it.id).put("nome", it.nome).put("cor", it.cor.name).put("pausada", it.pausada) })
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
