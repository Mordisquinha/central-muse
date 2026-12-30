package ai.letsjoin.centralmuse

/** Só na versão de ensaio: mesma tela, apontada para a página de teste local. */
class Ensaio : Principal() {
    /** Permite apontar a atualização para um servidor de teste local. */
    override fun montarAtualizacao(): Atualizacao {
        val origem = intent.getStringExtra("origem") ?: return super.montarAtualizacao()
        return Atualizacao(this, origem).also { a -> intent.getStringExtra("chave")?.let(a::guardarChave) }
    }

    override fun montar(): Central {
        val inicio = intent.getStringExtra("inicio") ?: "http://10.0.2.2:18080/index.html?pedidos"
        val arquivo = "ensaio.json"
        if (intent.getBooleanExtra("limpar", true)) java.io.File(filesDir, arquivo).delete()
        return Central(this, LivroDeContas(this, arquivo), Endereco(inicio, setOf("10.0.2.2"))).also { c ->
            repeat(intent.getIntExtra("contas", 0)) { c.adicionar("Ensaio ${'A' + it}", Cor.entries[it % Cor.entries.size]) }
        }
    }
}
