package ai.letsjoin.centralmuse

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInstaller
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import androidx.activity.ComponentActivity
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.lifecycleScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONObject
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.security.KeyStore
import java.security.MessageDigest
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

data class VersaoNova(val versao: String, val arquivo: String, val resumo: String)

private const val REPOSITORIO = "https://api.github.com/repos/Mordisquinha/central-muse"

/**
 * Procura versão nova nas releases do repositório privado, baixa e pede ao Android para instalar.
 * O APK não traz token: a pessoa cria um, só de leitura deste repositório, e ele fica cifrado no aparelho.
 */
class Atualizacao(private val tela: ComponentActivity, private val origem: String = REPOSITORIO) {
    val versao: String = tela.packageManager.getPackageInfo(tela.packageName, 0).versionName ?: "0"
    private val ajustes = tela.getSharedPreferences("atualizacao", Context.MODE_PRIVATE)
    private var chave by mutableStateOf(Cofre.abrir(ajustes.getString("chave", null)))

    var nova by mutableStateOf<VersaoNova?>(null)
        private set
    var andamento by mutableStateOf<String?>(null)
        private set
    var aviso by mutableStateOf<String?>(null)
    var perguntando by mutableStateOf(false)
    var editarChave by mutableStateOf(false)
    private var dispensado by mutableStateOf(ajustes.getBoolean("dispensado", false))
    private var procurouEm = 0L

    val temChave get() = chave != null
    val convidar get() = chave == null && !dispensado

    fun dispensar() {
        dispensado = true
        ajustes.edit().putBoolean("dispensado", true).apply()
    }

    fun guardarChave(texto: String) {
        val limpa = texto.trim()
        chave = limpa.ifEmpty { null }
        ajustes.edit().putString("chave", chave?.let(Cofre::fechar)).apply()
        nova = null
        if (chave != null) procurar(pedido = true)
    }

    /** Enquanto o app está na tela: ao abrir e a cada 6 horas. */
    suspend fun acompanhar() {
        while (true) {
            if (temChave && System.currentTimeMillis() - procurouEm > 6 * 3_600_000) procurar()
            delay(600_000)
        }
    }

    /** Com `pedido`, a pessoa tocou e sempre recebe resposta. */
    fun procurar(pedido: Boolean = false) {
        if (chave == null) {
            if (pedido) editarChave = true
            return
        }
        procurouEm = System.currentTimeMillis()
        tela.lifecycleScope.launch {
            try {
                val achada = withContext(Dispatchers.IO) { ler(String(pegar("$origem/releases/latest", "application/vnd.github+json"))) }
                if (achada != null && (achada != nova || pedido)) perguntando = true
                nova = achada
                if (achada == null && pedido) aviso = "Você já tem a versão mais recente ($versao)."
            } catch (e: Exception) {
                if (pedido) aviso = "Não consegui procurar. ${e.message}"
            }
        }
    }

    private fun ler(json: String): VersaoNova? {
        val o = JSONObject(json)
        val tag = o.getString("tag_name")
        if (o.getBoolean("draft") || o.getBoolean("prerelease") || !Regex("v\\d+(\\.\\d+){1,3}").matches(tag)) return null
        val a = o.getJSONArray("assets").objetos().firstOrNull { it.getString("name") == "Central-Muse.apk" } ?: return null
        val resumo = a.optString("digest")
        if (!maior(tag.drop(1), versao) || !Regex("sha256:[0-9a-f]{64}").matches(resumo)) return null
        return VersaoNova(tag.drop(1), a.getString("url"), resumo.drop(7))
    }

    fun atualizar() {
        val alvo = nova ?: return
        if (andamento != null) return
        perguntando = false
        if (!tela.packageManager.canRequestPackageInstalls()) {
            aviso = "Ligue a permissão para o Central Muse instalar apps, volte e toque em Atualizar."
            tela.startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:${tela.packageName}")))
            return
        }
        andamento = "Baixando a versão ${alvo.versao}"
        tela.lifecycleScope.launch {
            try {
                withContext(Dispatchers.IO) { instalar(baixar(alvo)) }
            } catch (e: Exception) {
                aviso = "Não atualizei. ${e.message}"
            } finally {
                andamento = null
            }
        }
    }

    private fun baixar(alvo: VersaoNova): File {
        val apk = File(tela.cacheDir, "atualizacao.apk")
        apk.writeBytes(pegar(alvo.arquivo, "application/octet-stream"))
        val resumo = MessageDigest.getInstance("SHA-256").digest(apk.readBytes()).joinToString("") { "%02x".format(it) }
        check(resumo == alvo.resumo) { "O arquivo chegou diferente do publicado." }
        // A assinatura quem confere é o Android: só instala por cima com a mesma chave.
        val info = tela.packageManager.getPackageArchiveInfo(apk.path, 0)
        val atual = tela.packageManager.getPackageInfo(tela.packageName, 0).longVersionCode
        check(info != null && info.packageName == tela.packageName && info.longVersionCode > atual) { "O pacote não é uma versão nova do Central Muse." }
        return apk
    }

    private fun instalar(apk: File) {
        val instalador = tela.packageManager.packageInstaller
        val pedido = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL).apply { setAppPackageName(tela.packageName) }
        val id = instalador.createSession(pedido)
        instalador.openSession(id).use { sessao ->
            sessao.openWrite("app.apk", 0, apk.length()).use { saida ->
                apk.inputStream().use { it.copyTo(saida) }
                sessao.fsync(saida)
            }
            val retorno = PendingIntent.getBroadcast(
                tela, id, Intent(tela, Instalador::class.java),
                PendingIntent.FLAG_UPDATE_CURRENT or if (Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0,
            )
            sessao.commit(retorno.intentSender)
        }
    }

    /** O token só vai para o endereço da API. O arquivo vem de um redirecionamento, sem ele. */
    private fun pegar(endereco: String, tipo: String): ByteArray {
        check(endereco.startsWith("$origem/")) { "Endereço inesperado." }
        var url = URL(endereco)
        var comChave = true
        repeat(4) {
            val c = url.openConnection() as HttpURLConnection
            c.instanceFollowRedirects = false
            c.connectTimeout = 20_000
            c.readTimeout = 60_000
            c.setRequestProperty("Accept", tipo)
            c.setRequestProperty("User-Agent", "CentralMuse")
            if (comChave) c.setRequestProperty("Authorization", "Bearer $chave")
            try {
                when (val codigo = c.responseCode) {
                    200 -> return c.inputStream.use { it.readBytes() }
                    301, 302, 303, 307, 308 -> {
                        url = URL(url, c.getHeaderField("Location"))
                        comChave = false
                    }
                    401 -> error("A chave foi recusada. Crie outra.")
                    403, 404 -> error("A chave não enxerga o repositório (erro $codigo).")
                    else -> error("O GitHub respondeu $codigo.")
                }
            } finally {
                c.disconnect()
            }
        }
        error("Muitos redirecionamentos.")
    }

    companion object {
        fun maior(a: String, b: String): Boolean {
            val x = a.split(".").map { it.toIntOrNull() ?: 0 }
            val y = b.split(".").map { it.toIntOrNull() ?: 0 }
            for (i in 0 until maxOf(x.size, y.size)) {
                val d = (x.getOrNull(i) ?: 0) - (y.getOrNull(i) ?: 0)
                if (d != 0) return d > 0
            }
            return false
        }
    }
}

/** Resposta do instalador do Android. A confirmação é sempre da pessoa. */
class Instalador : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.getIntExtra(PackageInstaller.EXTRA_STATUS, -999) != PackageInstaller.STATUS_PENDING_USER_ACTION) return
        @Suppress("DEPRECATION")
        val confirmar = intent.getParcelableExtra<Intent>(Intent.EXTRA_INTENT) ?: return
        context.startActivity(confirmar.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
    }
}

/** Cifra o token com uma chave que não sai do Keystore do aparelho. */
private object Cofre {
    private const val NOME = "atualizacao"

    private fun segredo(): SecretKey {
        val loja = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (loja.getKey(NOME, null) as? SecretKey)?.let { return it }
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore").run {
            init(
                KeyGenParameterSpec.Builder(NOME, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                    .setBlockModes(KeyProperties.BLOCK_MODE_GCM).setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE).build()
            )
            generateKey()
        }
    }

    fun fechar(texto: String): String {
        val c = Cipher.getInstance("AES/GCM/NoPadding").apply { init(Cipher.ENCRYPT_MODE, segredo()) }
        return Base64.encodeToString(c.iv + c.doFinal(texto.toByteArray()), Base64.NO_WRAP)
    }

    fun abrir(guardado: String?): String? = guardado?.let {
        runCatching {
            val dados = Base64.decode(it, Base64.NO_WRAP)
            val c = Cipher.getInstance("AES/GCM/NoPadding").apply { init(Cipher.DECRYPT_MODE, segredo(), GCMParameterSpec(128, dados, 0, 12)) }
            String(c.doFinal(dados, 12, dados.size - 12))
        }.getOrNull()
    }
}
