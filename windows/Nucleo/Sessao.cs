using System.Diagnostics;
using System.Security.Cryptography;
using System.Text.Json;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.WinForms;

namespace CentralMuse;

/// Uma conta aberta: página oficial do Muse num perfil de navegador só dela. Tudo roda na linha da janela.
public sealed class Sessao
{
    public Guid Id { get; }
    public Situacao Situacao { get; private set; } = Situacao.Carregando;
    public string? MotivoDaFalha { get; private set; }
    public IReadOnlyList<Pedido> Pedidos { get; private set; } = [];
    public Dictionary<string, DateTimeOffset> VistoEm { get; private set; } = [];
    public WebView2? Pagina { get; private set; }
    /// Último avatar visto deste agente, guardado em disco para aparecer já na abertura.
    public string? Avatar { get; private set; }
    /// O nome do agente, como o Muse o escreve.
    public string? NomeNoMuse { get; private set; }
    /// O que o agente faz agora, nas palavras do Muse ("está processando").
    public string? Atividade { get; private set; }

    public event Action? Mudou;
    /// Atalhos de teclado do app valem também com o foco dentro da página.
    public event KeyEventHandler? Tecla;

    private readonly Endereco endereco;
    private readonly Navegador navegador;
    private readonly Bastidor bastidor;
    private readonly string pastaDeAvatares;
    /// Mundo de JavaScript à parte, onde a ponte vive sem que a página a veja. Morre a cada página nova.
    private int? mundo;
    private bool navegando;
    /// Começo da leitura em curso. Página que não responde em 5 s não prende as próximas.
    private long? lendoDesde, pulsandoDesde, baixandoDesde;
    private string? pulso, avatarNaPagina;

    public Sessao(Guid id, Endereco endereco, Navegador navegador, Bastidor bastidor, string pastaDeAvatares)
    {
        (Id, this.endereco, this.navegador, this.bastidor, this.pastaDeAvatares) = (id, endereco, navegador, bastidor, pastaDeAvatares);
        Avatar = ArquivosDeAvatar().FirstOrDefault();
    }

    public string Perfil => $"conta-{Id:N}";

    // ---------- Ciclo de vida ----------

    public async void Abrir()
    {
        if (Pagina != null) return;
        var pagina = new WebView2 { DefaultBackgroundColor = Color.White };
        Pagina = pagina;
        Mudar(Situacao.Carregando);
        try
        {
            bastidor.Guardar(pagina);
            await navegador.Preparar(pagina, Perfil);
            if (Pagina != pagina) return;
            Ligar(pagina);
            pagina.CoreWebView2.Navigate(endereco.Inicio);
        }
        catch (Exception e)
        {
            // Pausar enquanto abre também cai aqui: aí não é falha.
            if (Pagina == pagina) Falhar(e.Message);
        }
    }

    public void Pausar()
    {
        Fechar();
        Mudar(Situacao.Pausada);
    }

    private void Fechar()
    {
        var pagina = Pagina;
        Pagina = null;
        mundo = null;
        lendoDesde = pulsandoDesde = baixandoDesde = null;
        pulso = Atividade = null;
        navegando = false;
        GuardarPedidos([]);
        pagina?.Dispose();
    }

    /// Apaga do PC o perfil inteiro da conta: cookies, sessão e cache.
    public async Task<bool> ApagarLogin()
    {
        try
        {
            if (Pagina?.CoreWebView2 == null)
            {
                Fechar();
                Pagina = new WebView2();
                bastidor.Guardar(Pagina);
                await navegador.Preparar(Pagina, Perfil);
            }
            Pagina!.CoreWebView2!.Profile.Delete();
            return true;
        }
        catch (Exception e) when (e is not OutOfMemoryException) { return false; }
        finally { Fechar(); }
    }

    public void IrParaInicio()
    {
        if (Pagina is { CoreWebView2: null }) { Fechar(); Abrir(); }
        else Pagina?.CoreWebView2.Navigate(endereco.Inicio);
    }

    public void Recarregar()
    {
        if (Pagina?.CoreWebView2 == null || Situacao == Situacao.Falha) IrParaInicio(); else Pagina.CoreWebView2.Reload();
    }

    private void Ligar(WebView2 pagina)
    {
        var c = pagina.CoreWebView2;
        // A página não fala com o app: só o app pergunta.
        c.Settings.IsWebMessageEnabled = false;
        c.NavigationStarting += (_, e) =>
        {
            if (!EsquemaPermitido(e.Uri)) { e.Cancel = true; return; }
            navegando = true;
            Mudar(Situacao.Carregando);
        };
        c.ContentLoading += (_, _) => mundo = null;
        c.NavigationCompleted += (_, e) =>
        {
            navegando = false;
            // Cancelamento é parte normal do login. Resposta com código é página de verdade, com erro ou não.
            if (e.IsSuccess || e.HttpStatusCode != 0 || e.WebErrorStatus == CoreWebView2WebErrorStatus.OperationCanceled)
            {
                if (Situacao == Situacao.Carregando) Mudar(Situacao.Desconhecida);
            }
            else Falhar(e.WebErrorStatus switch
            {
                CoreWebView2WebErrorStatus.HostNameNotResolved or CoreWebView2WebErrorStatus.Disconnected or CoreWebView2WebErrorStatus.CannotConnect
                    or CoreWebView2WebErrorStatus.ServerUnreachable => "Confira a internet deste PC.",
                CoreWebView2WebErrorStatus.Timeout => "O Muse demorou demais para responder.",
                var outro => $"O navegador respondeu: {outro}.",
            });
        };
        c.ProcessFailed += (_, e) =>
        {
            mundo = null;
            if (e.ProcessFailedKind == CoreWebView2ProcessFailedKind.RenderProcessExited && Pagina == pagina) c.Reload();
        };
        // `hatch://` e afins abririam outro app com a conta errada.
        c.LaunchingExternalUriScheme += (_, e) =>
        {
            e.Cancel = true;
            if (e.IsUserInitiated) Fora.Abrir(e.Uri, "mailto", "tel");
        };
        c.PermissionRequested += (_, e) =>
        {
            // Nos endereços do Muse, o próprio navegador pergunta à pessoa. Fora deles, não.
            var util = e.PermissionKind is CoreWebView2PermissionKind.Microphone or CoreWebView2PermissionKind.Camera or CoreWebView2PermissionKind.ClipboardRead;
            if (!util || !endereco.PermitePonte(e.Uri)) e.State = CoreWebView2PermissionState.Deny;
        };
        c.NewWindowRequested += async (_, e) =>
        {
            if (!Uri.TryCreate(e.Uri, UriKind.Absolute, out var u)) { e.Handled = true; return; }
            var janelinha = e.WindowFeatures.HasSize || e.WindowFeatures.HasPosition || u.Scheme == "about" || DaMeta(u.Host);
            e.Handled = true;
            if (!janelinha) { if (e.IsUserInitiated) Fora.Abrir(e.Uri, "https", "http"); return; }
            // Janela de login: fica no app, no mesmo perfil da conta.
            using var adiado = e.GetDeferral();
            try { e.NewWindow = await JanelaExtra.Abrir(navegador, Perfil, pagina.FindForm() is { } dono and not Bastidor ? dono : null); }
            catch (Exception erro) when (erro is not OutOfMemoryException) { }
        };
        pagina.KeyDown += (_, e) => Tecla?.Invoke(this, e);
    }

    internal static bool EsquemaPermitido(string uri) =>
        Uri.TryCreate(uri, UriKind.Absolute, out var u) && u.Scheme is "https" or "http" or "about" or "blob" or "data";

    internal static bool DaMeta(string host) =>
        new[] { "muse.ai", "meta.ai", "meta.com", "facebook.com", "instagram.com" }.Any(d => host == d || host.EndsWith("." + d, StringComparison.OrdinalIgnoreCase));

    private void Falhar(string motivo)
    {
        GuardarPedidos([]);
        MotivoDaFalha = motivo;
        Mudar(Situacao.Falha);
    }

    private void Mudar(Situacao nova)
    {
        if (Situacao == nova) return;
        Situacao = nova;
        Mudou?.Invoke();
    }

    // ---------- Leitura ----------

    /// O texto que a pessoa vê ao lado do nome.
    public string Estado => Situacao.Lida() && Atividade is { Length: > 0 } a ? char.ToUpper(a[0]) + a[1..] : Situacao.Texto();

    private static bool Ocupada(long? desde) => desde is { } d && Stopwatch.GetElapsedTime(d).TotalSeconds < 5;

    /// Olhada rápida, várias vezes por segundo. Só faz a leitura completa se algo mudou.
    public async Task Pulsar()
    {
        if (Pagina == null || pulso == null || Ocupada(pulsandoDesde) || Ocupada(lendoDesde)) return;
        var inicio = Stopwatch.GetTimestamp();
        pulsandoDesde = inicio;
        var novo = await Chamar("p.pulso()");
        if (pulsandoDesde != inicio) return;
        pulsandoDesde = null;
        if (novo != null && novo != pulso) await Ler();
    }

    public async Task Ler()
    {
        if (Pagina is not { CoreWebView2: { } nucleo } pagina || Ocupada(lendoDesde) || Situacao == Situacao.Falha) return;
        if (navegando && Situacao == Situacao.Carregando) return;
        if (!endereco.PermitePonte(nucleo.Source))
        {
            GuardarPedidos([]);
            Mudar(nucleo.Source is "" or "about:blank" ? Situacao.Carregando : Situacao.ForaDoMuse);
            return;
        }
        var inicio = Stopwatch.GetTimestamp();
        lendoDesde = inicio;
        try
        {
            var json = await Chamar("JSON.stringify(p.estado())");
            if (json == null || Pagina != pagina || lendoDesde != inicio) return;
            if (JsonSerializer.Deserialize<Leitura>(json) is not { } l) return;
            pulso = l.Pulso;
            GuardarPedidos(l.Pedidos);
            var mudou = (l.Nome != null && l.Nome != NomeNoMuse) || l.Atividade != Atividade;
            NomeNoMuse = l.Nome ?? NomeNoMuse;
            Atividade = l.Atividade;
            Mudar(l.Situacao switch
            {
                "entrar" => Situacao.Entrar,
                "pronto" => Situacao.Pronto,
                "trabalhando" => Situacao.Trabalhando,
                "inativo" => Situacao.Inativo,
                _ => Situacao.Desconhecida,
            });
            if (mudou) Mudou?.Invoke();
            // Por último e à parte: o download do vídeo não pode segurar o status.
            if (l.Avatar != null && !Ocupada(baixandoDesde)) _ = AtualizarAvatar(l.Avatar, inicio);
        }
        catch (JsonException) { }
        finally { if (lendoDesde == inicio) lendoDesde = null; }
    }

    /// Com a leitura desligada nos ajustes, nada da página é inspecionado.
    public void EsquecerLeitura()
    {
        GuardarPedidos([]);
        pulso = Atividade = null;
        if (Pagina != null && Situacao is not (Situacao.Falha or Situacao.Carregando)) Mudar(Situacao.Desconhecida);
    }

    private void GuardarPedidos(IReadOnlyList<Pedido> novos)
    {
        if (novos.Count == Pedidos.Count && novos.Zip(Pedidos).All(x => x.First.IgualA(x.Second))) return;
        var agora = DateTimeOffset.Now;
        VistoEm = novos.DistinctBy(p => p.Id).ToDictionary(p => p.Id, p => VistoEm.GetValueOrDefault(p.Id, agora));
        Pedidos = novos;
        Mudou?.Invoke();
    }

    // ---------- Avatar ----------

    private string[] ArquivosDeAvatar() => Directory.Exists(pastaDeAvatares) ? Directory.GetFiles(pastaDeAvatares, $"{Id:N}-*.mp4") : [];

    /// Só baixa quando a página troca de vídeo. Sem vídeo na tela, mantém o último.
    private async Task AtualizarAvatar(string novo, long inicio)
    {
        if (novo == avatarNaPagina) return;
        baixandoDesde = inicio;
        try
        {
            var base64 = await Chamar("p.baixarAvatar(v.endereco)", new { endereco = novo });
            if (string.IsNullOrEmpty(base64) || Pagina == null) return;
            var dados = Convert.FromBase64String(base64);
            avatarNaPagina = novo;
            // O nome muda junto com o conteúdo, para a tela saber que trocou.
            var destino = Path.Combine(pastaDeAvatares, $"{Id:N}-{Convert.ToHexStringLower(SHA256.HashData(dados))[..16]}.mp4");
            if (destino == Avatar) return;
            Directory.CreateDirectory(pastaDeAvatares);
            await File.WriteAllBytesAsync(destino, dados);
            Avatar = destino;
            Mudou?.Invoke();
            Apagar(ArquivosDeAvatar().Where(a => a != destino));
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException or FormatException) { }
        finally { if (baixandoDesde == inicio) baixandoDesde = null; }
    }

    public void ApagarAvatar()
    {
        Avatar = avatarNaPagina = null;
        Apagar(ArquivosDeAvatar());
    }

    // O vídeo ainda pode estar tocando na barra lateral: o que não sair agora sai na próxima troca.
    private static void Apagar(IEnumerable<string> arquivos)
    {
        foreach (var a in arquivos) try { File.Delete(a); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { }
    }

    // ---------- Ações, sempre a partir de um clique da pessoa ----------

    public async Task<Entrega> Entregar(string texto, bool apertar)
    {
        if (Pagina == null) return Entrega.NaoEnviado("Agente pausado");
        // O campo do Muse conta quebras de linha com \n.
        texto = texto.ReplaceLineEndings("\n");
        var escrita = await Chamar("p.escrever(v.texto)", new { texto }, acao: true);
        if (escrita == null) return Entrega.NaoEnviado("Página fora do Muse");
        if (escrita != "ok") return Entrega.NaoEnviado(Motivo(escrita));
        if (!apertar) return Entrega.Preenchido;

        var clique = "desligado";
        for (var i = 0; i < 15 && clique == "desligado"; i++)
        {
            await Task.Delay(200);
            if (await Chamar("p.apertarEnviar(v.texto)", new { texto }, acao: true) is not { } r) return Entrega.Incerto("A página mudou no meio do envio. Confira a conversa");
            clique = r;
        }
        // Texto ficou no campo: a pessoa vê e decide. O app não tenta de novo.
        if (clique != "ok") return Entrega.NaoEnviado($"{Motivo(clique)}. O texto ficou no campo");

        for (var i = 0; i < 20; i++)
        {
            await Task.Delay(200);
            if (await Chamar("p.conferir(v.texto)", new { texto }) == "enviado") return Entrega.Enviado;
        }
        return Entrega.Incerto("Cliquei em enviar, mas a página não confirmou");
    }

    /// Devolve `null` se o botão certo foi apertado, ou o motivo da recusa.
    public async Task<string?> Decidir(string pedido, string opcao)
    {
        var r = await Chamar("p.decidir(v.pedido, v.opcao)", new { pedido, opcao }, acao: true) ?? "sumiu";
        if (r != "ok") return Motivo(r);
        GuardarPedidos([.. Pedidos.Where(p => p.Id != pedido)]);
        return null;
    }

    public async Task<string> Diagnostico() =>
        await Chamar("JSON.stringify(p.diagnostico(), null, 2)") ?? "A página atual não é a do Muse, então nada foi lido.";

    private static string Motivo(string codigo) => codigo switch
    {
        "entrar" => "Precisa entrar na conta",
        "sem_campo" => "Não achei o campo de mensagem",
        "rascunho" => "Já existe um rascunho no campo",
        "nao_escreveu" => "A página não aceitou o texto",
        "mudou" => "O texto do campo mudou",
        "sem_botao" => "Não achei o botão de enviar",
        "desligado" => "O botão está desativado na página",
        "sumiu" => "O pedido mudou ou já foi respondido",
        "ambiguo" => "Há pedidos iguais. Responda na conversa",
        _ => "Falha inesperada",
    };

    // ---------- Conversa com a ponte ----------

    /// Roda uma expressão da ponte. `null` quando a página não é do Muse ou mudou no meio.
    /// Leitura pode ser refeita. Ação roda no máximo uma vez: um erro depois do clique não vira um segundo clique.
    private async Task<string?> Chamar(string expressao, object? valores = null, bool acao = false)
    {
        var corpo = $"(async () => {{ if (!{JsonSerializer.Serialize(endereco.Hospedes)}.includes(location.hostname)) return null; const p = globalThis.__ponte, v = {JsonSerializer.Serialize(valores)}; return {expressao}; }})()";
        for (var tentativa = 0; tentativa < 2; tentativa++)
        {
            // A página pode navegar entre esta checagem e a execução: o próprio script confere de novo.
            if (Pagina?.CoreWebView2 is not { } c || !endereco.PermitePonte(c.Source)) return null;
            var comecou = false;
            try
            {
                mundo ??= await CriarMundo(c);
                if (acao) await Avaliar(c, mundo.Value, "''", false);
                comecou = acao;
                return await Avaliar(c, mundo.Value, corpo, true);
            }
            catch (Exception e) when (e is not OutOfMemoryException)
            {
                // O mundo morreu com a página antiga.
                mundo = null;
                if (comecou) return null;
            }
        }
        return null;
    }

    private static async Task<int> CriarMundo(CoreWebView2 c)
    {
        using var arvore = JsonDocument.Parse(await c.CallDevToolsProtocolMethodAsync("Page.getFrameTree", "{}"));
        var quadro = arvore.RootElement.GetProperty("frameTree").GetProperty("frame").GetProperty("id").GetString();
        using var criado = JsonDocument.Parse(await c.CallDevToolsProtocolMethodAsync("Page.createIsolatedWorld",
            JsonSerializer.Serialize(new { frameId = quadro, worldName = "central-muse" })));
        var id = criado.RootElement.GetProperty("executionContextId").GetInt32();
        await Avaliar(c, id, $"globalThis.__ponte = {Fonte}; ''", false);
        return id;
    }

    private static async Task<string?> Avaliar(CoreWebView2 c, int mundo, string expressao, bool espera)
    {
        using var r = JsonDocument.Parse(await c.CallDevToolsProtocolMethodAsync("Runtime.evaluate",
            JsonSerializer.Serialize(new { expression = expressao, contextId = mundo, awaitPromise = espera, returnByValue = true })));
        if (r.RootElement.TryGetProperty("exceptionDetails", out _)) return null;
        return r.RootElement.GetProperty("result").TryGetProperty("value", out var v) && v.ValueKind == JsonValueKind.String ? v.GetString() : null;
    }

    private static readonly string Fonte = LerFonte();

    private static string LerFonte()
    {
        using var s = typeof(Sessao).Assembly.GetManifestResourceStream("ponte.js") ?? throw new InvalidOperationException("ponte.js não está no app");
        return new StreamReader(s).ReadToEnd().Trim();
    }
}

/// Janela que a página abriu, como o login com outro serviço.
sealed class JanelaExtra : Form
{
    public static async Task<CoreWebView2> Abrir(Navegador navegador, string perfil, Form? dono)
    {
        var j = new JanelaExtra { Text = "Central Muse", ClientSize = new(520, 680), StartPosition = dono == null ? FormStartPosition.CenterScreen : FormStartPosition.CenterParent, ShowInTaskbar = false, MinimizeBox = false, BackColor = Color.White, Icon = dono?.Icon };
        var vista = new WebView2 { Dock = DockStyle.Fill };
        j.Controls.Add(vista);
        if (dono != null) j.Show(dono); else j.Show();
        await navegador.Preparar(vista, perfil);
        var c = vista.CoreWebView2;
        c.Settings.IsWebMessageEnabled = false;
        // Mostra em que site a pessoa está digitando a senha.
        c.SourceChanged += (_, _) => j.Text = Uri.TryCreate(c.Source, UriKind.Absolute, out var u) && u.Host != "" ? u.Host : "Central Muse";
        c.NavigationStarting += (_, e) => e.Cancel = !Sessao.EsquemaPermitido(e.Uri);
        c.LaunchingExternalUriScheme += (_, e) => e.Cancel = true;
        c.NewWindowRequested += (_, e) => { e.Handled = true; if (e.IsUserInitiated) Fora.Abrir(e.Uri, "https", "http"); };
        c.WindowCloseRequested += (_, _) => j.Close();
        return c;
    }
}

/// Entrega um endereço ao Windows, só dos tipos esperados.
static class Fora
{
    public static void Abrir(string uri, params string[] esquemas)
    {
        if (!Uri.TryCreate(uri, UriKind.Absolute, out var u) || !esquemas.Contains(u.Scheme)) return;
        try { Process.Start(new ProcessStartInfo(u.AbsoluteUri) { UseShellExecute = true })?.Dispose(); } catch (System.ComponentModel.Win32Exception) { }
    }
}
