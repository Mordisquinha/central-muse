package ai.letsjoin.centralmuse

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.webkit.ValueCallback
import android.webkit.WebChromeClient
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.lifecycleScope
import androidx.lifecycle.repeatOnLifecycle
import kotlinx.coroutines.launch

open class Principal : ComponentActivity() {
    lateinit var central: Central
        private set
    private lateinit var atualizacao: Atualizacao
    private var esperando: ValueCallback<Array<Uri>>? = null
    private val seletor = registerForActivityResult(ActivityResultContracts.StartActivityForResult()) {
        esperando?.onReceiveValue(WebChromeClient.FileChooserParams.parseResult(it.resultCode, it.data))
        esperando = null
    }

    private var aoAutorizar: ((Boolean) -> Unit)? = null
    private val autorizacao = registerForActivityResult(ActivityResultContracts.RequestMultiplePermissions()) {
        aoAutorizar?.invoke(it.isNotEmpty() && it.values.all { sim -> sim })
        aoAutorizar = null
    }

    private fun pedirPermissoes(quais: Array<String>, resposta: (Boolean) -> Unit) {
        aoAutorizar?.invoke(false)
        aoAutorizar = resposta
        autorizacao.launch(quais)
    }

    protected open fun montar() = Central(this)
    protected open fun montarAtualizacao() = Atualizacao(this)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        central = montar()
        atualizacao = montarAtualizacao()
        setContent { Tema { Raiz(central, atualizacao, ::abrirSeletor, ::pedirPermissoes) } }
        // Sem leitura em segundo plano: o Android congela páginas de apps fechados de qualquer forma.
        lifecycleScope.launch { repeatOnLifecycle(Lifecycle.State.STARTED) { central.acompanhar() } }
        lifecycleScope.launch { repeatOnLifecycle(Lifecycle.State.STARTED) { atualizacao.acompanhar() } }
    }

    private fun abrirSeletor(pedido: Intent, retorno: ValueCallback<Array<Uri>>) {
        esperando?.onReceiveValue(null)
        esperando = retorno
        runCatching { seletor.launch(pedido) }.onFailure {
            retorno.onReceiveValue(null)
            esperando = null
        }
    }

    override fun onDestroy() {
        central.encerrar()
        super.onDestroy()
    }
}
