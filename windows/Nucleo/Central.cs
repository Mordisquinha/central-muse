using System.Text.Json;

namespace CentralMuse;

public enum Tela { Mural, Aprovacoes, Agente }

public sealed record Pendencia(Sessao Sessao, Conta Conta, Pedido Pedido, DateTimeOffset Desde)
{
    public string Id => $"{Conta.Id}-{Pedido.Id}";
}

/// Todas as contas, a leitura delas e o envio para várias.
public sealed class Central
{
    private readonly LivroDeContas livro;
    private readonly Endereco endereco;
    private readonly Navegador navegador;
    private readonly Bastidor bastidor;
    private readonly string avatares;
    private readonly bool podeGravar = true;
    private readonly List<Conta> contas = [];
    private readonly Dictionary<Guid, Sessao> sessoes = [];
    private HashSet<string> avisados = [];

    public IReadOnlyList<Conta> Contas => contas;
    public IReadOnlyDictionary<Guid, Sessao> Sessoes => sessoes;
    public Dictionary<Guid, Entrega> Entregas { get; private set; } = [];
    public HashSet<Guid> ForaDoDisparo { get; } = [];
    public bool Disparando { get; private set; }
    public Ajustes Ajustes { get; }
    public Tela Tela { get; private set; } = Tela.Mural;
    public Guid Aberto { get; private set; }
    public string? Aviso { get; set; }

    public event Action? Mudou;
    /// Atalho apertado com o foco dentro de uma página.
    public event KeyEventHandler? Tecla;
    /// Pedido novo de aprovação. Quem ouve decide se vira notificação.
    public event Action<Pendencia>? PedidoNovo;

    public Central(LivroDeContas livro, Endereco endereco, Navegador navegador, Bastidor bastidor, string avatares, Ajustes ajustes)
    {
        (this.livro, this.endereco, this.navegador, this.bastidor, this.avatares, Ajustes) = (livro, endereco, navegador, bastidor, avatares, ajustes);
        try { contas = livro.Ler(); }
        catch (Exception e) when (e is JsonException or IOException or UnauthorizedAccessException)
        {
            // Arquivo ilegível: não sobrescrever, para não perder a lista.
            podeGravar = false;
            Aviso = "Não consegui ler a lista de contas. Nada será sobrescrito.";
        }
        foreach (var c in contas) Ligar(c);
    }

    private void Ligar(Conta conta)
    {
        var s = new Sessao(conta.Id, endereco, navegador, bastidor, avatares);
        s.Mudou += () => { AdotarNomes(); Mudou?.Invoke(); };
        s.Tecla += (o, e) => Tecla?.Invoke(o, e);
        sessoes[conta.Id] = s;
        if (conta.Pausada) s.Pausar(); else s.Abrir();
    }

    public void Avisar() => Mudou?.Invoke();

    public void Ir(Tela tela, Guid agente = default)
    {
        if (tela == Tela.Agente && !sessoes.ContainsKey(agente)) return;
        (Tela, Aberto) = (tela, agente);
        Mudou?.Invoke();
    }

    // ---------- Contas ----------

    /// Um toque: entra um agente com a próxima cor livre e abre o login. O nome vem do Muse depois.
    public Conta Adicionar(string? nome = null)
    {
        var paleta = Cores.Tabela.Select(c => c.Nome).ToArray();
        var conta = new Conta { Nome = nome ?? Conta.SemNome, Cor = paleta.FirstOrDefault(c => contas.All(x => x.Cor != c)) ?? paleta[contas.Count % paleta.Length] };
        contas.Add(conta);
        Ligar(conta);
        Gravar();
        Ir(Tela.Agente, conta.Id);
        return conta;
    }

    public void MudarCor(Guid id, string cor)
    {
        if (contas.Find(c => c.Id == id) is not { } conta || !Cores.Valida(cor)) return;
        conta.Cor = cor;
        Gravar();
    }

    public void Pausar(Guid id, bool pausada)
    {
        if (contas.Find(c => c.Id == id) is not { } conta || conta.Pausada == pausada) return;
        conta.Pausada = pausada;
        if (pausada) sessoes[id].Pausar(); else sessoes[id].Abrir();
        Gravar();
    }

    public void AdotarNomes()
    {
        var mudou = false;
        foreach (var c in contas)
            if (sessoes[c.Id].NomeNoMuse is { } nome && nome != c.Nome) { c.Nome = nome; mudou = true; }
        if (mudou) Gravar();
    }

    /// Põe o agente antes de outro, ou no fim.
    public void Mover(Guid id, Guid? antesDe)
    {
        if (id == antesDe || contas.Find(c => c.Id == id) is not { } conta) return;
        contas.Remove(conta);
        var i = contas.FindIndex(c => c.Id == antesDe);
        contas.Insert(i < 0 ? contas.Count : i, conta);
        Gravar();
    }

    /// Tira a conta do app e apaga o login guardado neste PC. Não mexe na conta na Meta.
    public async Task Remover(Guid id)
    {
        if (!sessoes.Remove(id, out var s)) return;
        contas.RemoveAll(c => c.Id == id);
        ForaDoDisparo.Remove(id);
        Entregas.Remove(id);
        if (Aberto == id) (Tela, Aberto) = (Tela.Mural, default);
        Gravar();
        s.ApagarAvatar();
        if (!await s.ApagarLogin()) Aviso = "A conta saiu da lista, mas o login guardado não pôde ser apagado agora.";
        Mudou?.Invoke();
    }

    private void Gravar()
    {
        if (podeGravar)
            try { livro.Gravar(contas); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { Aviso = $"Não consegui salvar a lista de contas: {e.Message}"; }
        Mudou?.Invoke();
    }

    // ---------- Leitura ----------

    public IReadOnlyList<Pendencia> Pendencias =>
        [.. contas.SelectMany(c => sessoes[c.Id].Pedidos.Select(p => new Pendencia(sessoes[c.Id], c, p, sessoes[c.Id].VistoEm.GetValueOrDefault(p.Id, DateTimeOffset.Now)))).OrderBy(p => p.Desde)];

    public async Task Acompanhar(CancellationToken fim)
    {
        async Task Pulso()
        {
            while (!fim.IsCancellationRequested)
            {
                if (Ajustes.Leitura) foreach (var s in sessoes.Values.ToArray()) _ = s.Pulsar();
                await Task.Delay(250, CancellationToken.None);
            }
        }
        _ = Pulso();
        while (!fim.IsCancellationRequested)
        {
            // Cada página é lida por conta própria: uma travada não segura as outras.
            foreach (var s in sessoes.Values.ToArray()) if (Ajustes.Leitura) _ = s.Ler(); else s.EsquecerLeitura();
            await Task.Delay(300, CancellationToken.None);
            AvisarNovos();
            await Task.Delay(1200, CancellationToken.None);
        }
    }

    private void AvisarNovos()
    {
        var atuais = Pendencias;
        var novos = atuais.Where(p => !avisados.Contains(p.Id)).ToArray();
        avisados = [.. atuais.Select(p => p.Id)];
        if (Ajustes.Avisos) foreach (var p in novos) PedidoNovo?.Invoke(p);
    }

    // ---------- Envio ----------

    public IReadOnlyList<Conta> Destinatarios => [.. contas.Where(c => !ForaDoDisparo.Contains(c.Id) && !c.Pausada)];

    public async Task Disparar(string texto, bool apertar)
    {
        var alvos = Destinatarios;
        if (Disparando || alvos.Count == 0 || string.IsNullOrWhiteSpace(texto)) return;
        Disparando = true;
        Entregas = alvos.ToDictionary(c => c.Id, _ => Entrega.Enviando);
        Mudou?.Invoke();
        await Task.WhenAll(alvos.Select(async c =>
        {
            Entrega e;
            try { e = await sessoes[c.Id].Entregar(texto, apertar); } catch (Exception erro) when (erro is not OutOfMemoryException) { e = Entrega.Incerto("A página fechou no meio do envio"); }
            if (sessoes.ContainsKey(c.Id)) Entregas[c.Id] = e;
            Mudou?.Invoke();
        }));
        Disparando = false;
        Mudou?.Invoke();
    }

    public void LimparEntregas() { Entregas = []; Mudou?.Invoke(); }
}
