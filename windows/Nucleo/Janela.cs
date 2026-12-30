using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Text.Json;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.WinForms;

namespace CentralMuse;

/// A janela do app. A moldura (barra lateral, cartões, avisos) é a página local `casca/`;
/// as páginas do Muse são navegadores à parte, postos por cima nos lugares que a casca indica.
public sealed class Janela : Form
{
    private const string SiteDaCasca = "casca.centralmuse.example", SiteDosAvatares = "avatares.centralmuse.example";
    private static readonly JsonSerializerOptions Formato = new() { PropertyNamingPolicy = JsonNamingPolicy.CamelCase };

    public Central Central { get; }
    public Atualizador Atualizador { get; }
    internal WebView2 Casca { get; } = new() { Dock = DockStyle.Fill, DefaultBackgroundColor = Color.FromArgb(0xF6, 0xF6, 0xF7) };
    private readonly Navegador navegador;
    private readonly Bastidor bastidor;
    private readonly string pastaDosAvatares;
    private readonly bool bandeja;
    private readonly NotifyIcon icone = new();
    private readonly CancellationTokenSource fim = new();
    private readonly Stopwatch vida = Stopwatch.StartNew();
    private Dictionary<Guid, Rectangle> palcos = [];
    private readonly Dictionary<string, (bool Ocupado, string? Erro)> decisoes = [];
    private (string Tipo, Guid Id)? modal;
    private int foco;
    private string ultimo = "";
    private bool cascaPronta, saindo;

    public Janela(Central central, Atualizador atualizador, Navegador navegador, Bastidor bastidor, string pastaDosAvatares, bool bandeja = true)
    {
        (Central, Atualizador, this.navegador, this.bastidor, this.pastaDosAvatares, this.bandeja) = (central, atualizador, navegador, bastidor, pastaDosAvatares, bandeja);
        Text = "Central Muse";
        Icon = LerIcone();
        BackColor = Casca.DefaultBackgroundColor;
        AutoScaleMode = AutoScaleMode.Dpi;
        Font = new Font("Segoe UI", 9F);
        // Medidas do desenho, na escala da tela, sem passar do tamanho dela.
        var util = Screen.PrimaryScreen?.WorkingArea.Size ?? new(1280, 720);
        Size NaEscala(int l, int a) => new(Math.Min(LogicalToDeviceUnits(l), util.Width), Math.Min(LogicalToDeviceUnits(a), util.Height));
        MinimumSize = NaEscala(820, 560);
        Size = NaEscala(1320, 860);
        StartPosition = FormStartPosition.CenterScreen;
        if (central.Ajustes.Janela is [var x, var y, var l, var a] && Screen.AllScreens.Any(t => t.WorkingArea.IntersectsWith(new(x + 40, y + 10, Math.Max(l - 80, 1), 30))))
            (StartPosition, Bounds) = (FormStartPosition.Manual, new(x, y, l, a));
        if (central.Ajustes.Maximizada) WindowState = FormWindowState.Maximized;
        Controls.Add(Casca);
        central.Mudou += Publicar;
        central.Tecla += Atalho;
        central.PedidoNovo += p => { if (ActiveForm == null) Avisos.Pedido(p); };
        atualizador.Mudou += Publicar;
        if (!bandeja) return;
        icone.Text = "Central Muse";
        icone.Icon = Icon;
        icone.ContextMenuStrip = Lista(("Abrir", Mostrar), ("Buscar atualização…", () => { Mostrar(); _ = Atualizador.Procurar(pedido: true); }), ("", null), ("Sair", Sair));
        icone.MouseClick += (_, e) => { if (e.Button == MouseButtons.Left) Mostrar(); };
        icone.Visible = true;
    }

    internal static Icon LerIcone() => new(typeof(Janela).Assembly.GetManifestResourceStream("icone.ico")!);

    // ---------- Vida da janela ----------

    protected override async void OnLoad(EventArgs e)
    {
        base.OnLoad(e);
        try
        {
            await navegador.Preparar(Casca, Navegador.PerfilDaCasca);
            var c = Casca.CoreWebView2;
            Directory.CreateDirectory(pastaDosAvatares);
            c.SetVirtualHostNameToFolderMapping(SiteDaCasca, Path.Combine(AppContext.BaseDirectory, "casca"), CoreWebView2HostResourceAccessKind.Deny);
            c.SetVirtualHostNameToFolderMapping(SiteDosAvatares, pastaDosAvatares, CoreWebView2HostResourceAccessKind.DenyCors);
            c.Settings.IsZoomControlEnabled = false;
            c.Settings.AreDefaultContextMenusEnabled = false;
            c.Settings.AreBrowserAcceleratorKeysEnabled = false;
            // A casca é local e fica nela: nenhum endereço de fora abre aqui.
            c.NavigationStarting += (_, n) => n.Cancel = !n.Uri.StartsWith($"https://{SiteDaCasca}/", StringComparison.Ordinal);
            c.NewWindowRequested += (_, n) => n.Handled = true;
            c.WebMessageReceived += (_, m) => Receber(m.WebMessageAsJson);
            c.ProcessFailed += (_, f) => Reviver(f.ProcessFailedKind);
            Casca.KeyDown += Atalho;
            c.Navigate($"https://{SiteDaCasca}/index.html");
        }
        catch (Exception erro) when (erro is not OutOfMemoryException)
        {
            MessageBox.Show(this, $"O navegador do Windows (WebView2) não abriu.\n\n{erro.Message}", "Central Muse", MessageBoxButtons.OK, MessageBoxIcon.Warning);
        }
        _ = Central.Acompanhar(fim.Token);
    }

    /// Sem o processo do navegador não sobra página nenhuma: o app reabre, mas não em ciclo.
    private void Reviver(CoreWebView2ProcessFailedKind o)
    {
        if (o == CoreWebView2ProcessFailedKind.RenderProcessExited) { cascaPronta = false; Casca.CoreWebView2.Reload(); }
        if (o != CoreWebView2ProcessFailedKind.BrowserProcessExited || saindo) return;
        if (vida.Elapsed.TotalSeconds > 60) { Sair(); Process.Start(new ProcessStartInfo(Environment.ProcessPath!, "--esperar") { UseShellExecute = false })?.Dispose(); }
        else MessageBox.Show("O navegador do Windows (WebView2) fechou sozinho. Abra o Central Muse de novo.", "Central Muse");
    }

    protected override void OnHandleCreated(EventArgs e)
    {
        base.OnHandleCreated(e);
        // Barra de título clara, da cor da barra lateral (Windows 11; o 10 ignora a cor).
        int escuro = 0, cor = 0xF7F6F6;
        _ = DwmSetWindowAttribute(Handle, 20, ref escuro, 4);
        _ = DwmSetWindowAttribute(Handle, 35, ref cor, 4);
    }

    protected override void OnResize(EventArgs e)
    {
        base.OnResize(e);
        Acomodar();
    }

    protected override void OnFormClosing(FormClosingEventArgs e)
    {
        base.OnFormClosing(e);
        GuardarLugar();
        if (saindo || !bandeja || e.CloseReason != CloseReason.UserClosing) { fim.Cancel(); icone.Visible = false; return; }
        // Fechar a janela não para os avisos de aprovação. Sair é no ícone da bandeja.
        e.Cancel = true;
        Hide();
        Acomodar();
        if (Central.Ajustes.SabeDaBandeja) return;
        Central.Ajustes.SabeDaBandeja = true;
        Central.Ajustes.Gravar();
        icone.ShowBalloonTip(8000, "O Central Muse continua aberto", "Ele segue avisando dos pedidos. Para sair, clique com o botão direito no ícone ao lado do relógio.", ToolTipIcon.None);
    }

    private void GuardarLugar()
    {
        var b = WindowState == FormWindowState.Normal ? Bounds : RestoreBounds;
        Central.Ajustes.Janela = [b.X, b.Y, b.Width, b.Height];
        Central.Ajustes.Maximizada = WindowState == FormWindowState.Maximized;
        Central.Ajustes.Gravar();
    }

    public void Mostrar()
    {
        Show();
        if (WindowState == FormWindowState.Minimized) WindowState = Central.Ajustes.Maximizada ? FormWindowState.Maximized : FormWindowState.Normal;
        Activate();
        SetForegroundWindow(Handle);
        Acomodar();
    }

    public void Sair()
    {
        saindo = true;
        Close();
        Application.Exit();
    }

    /// Chamado de fora: outro clique no ícone, ou uma notificação.
    public async void Atender(string pedido)
    {
        Mostrar();
        if (!pedido.StartsWith(Avisos.Esquema, StringComparison.Ordinal)) return;
        var partes = pedido[Avisos.Esquema.Length..].Trim('/').Split('?', 2);
        if (partes[0] == "aprovacoes") Central.Ir(Tela.Aprovacoes);
        if (partes[0] != "atualizar") return;
        var aceito = partes.Length == 2 && partes[1] is { Length: 32 } senha && senha == Central.Ajustes.SenhaDoAviso;
        // Sem a senha do aviso, ninguém aceitou nada: o app só pergunta.
        await Atualizador.Procurar(pedido: !aceito, perguntar: !aceito);
        if (!aceito) return;
        Central.Ajustes.SenhaDoAviso = null;
        Central.Ajustes.Gravar();
        await Atualizador.Atualizar();
    }

    // ---------- Páginas no lugar ----------

    /// Põe cada página onde ela deve estar: no lugar que a casca indicou ou, sem lugar, nos bastidores.
    private void Acomodar()
    {
        if (IsDisposed || Disposing) return;
        var naTela = Visible && WindowState != FormWindowState.Minimized;
        foreach (var s in Central.Sessoes.Values)
        {
            if (s.Pagina is not { IsDisposed: false } p) continue;
            if (naTela && palcos.TryGetValue(s.Id, out var lugar))
            {
                if (p.Bounds != lugar) p.Bounds = lugar;
                if (p.Parent == this) continue;
                p.Parent = this;
                p.BringToFront();
            }
            else bastidor.Guardar(p);
        }
    }

    // ---------- Conversa com a casca ----------

    private object Estado()
    {
        var pendencias = Central.Pendencias;
        return new
        {
            tipo = "estado",
            tela = Central.Tela.ToString().ToLowerInvariant(),
            aberto = Central.Aberto,
            contas = Central.Contas.Select(c =>
            {
                var s = Central.Sessoes[c.Id];
                return new
                {
                    c.Id, c.Nome, c.Iniciais, c.Cor, hex = Cores.Hex(c.Cor), c.Pausada,
                    situacao = s.Situacao.ToString().ToLowerInvariant(), ponto = s.Situacao.Ponto(), s.Estado, motivo = s.MotivoDaFalha,
                    lida = s.Situacao.Lida(), pedidos = s.Pedidos.Count,
                    avatar = s.Avatar is { } a ? $"https://{SiteDosAvatares}/{Path.GetFileName(a)}" : null,
                    dentro = !Central.ForaDoDisparo.Contains(c.Id),
                    entrega = Central.Entregas.TryGetValue(c.Id, out var e) ? new { tipo = e.Tipo.ToString().ToLowerInvariant(), e.Texto } : null,
                };
            }),
            pendencias = pendencias.Select(p => new
            {
                chave = p.Id, conta = p.Conta.Id, p.Pedido, desde = p.Desde.ToUnixTimeMilliseconds(),
                ocupado = decisoes.GetValueOrDefault(p.Id).Ocupado, erro = decisoes.GetValueOrDefault(p.Id).Erro,
            }),
            disparando = Central.Disparando,
            aviso = Central.Aviso ?? Atualizador.Aviso,
            versao = new { Atualizador.Atual, nova = Atualizador.Nova?.Versao, Atualizador.Perguntando, Atualizador.Ocupado },
            ajustes = new { Central.Ajustes.Leitura, Central.Ajustes.Avisos },
            modal = modal is { } m ? new { m.Tipo, m.Id } : null,
            cores = Cores.Tabela.Select(c => new { c.Nome, c.Rotulo, c.Hex }),
            foco,
        };
    }

    private void Publicar()
    {
        if (IsDisposed || Disposing) return;
        Emblema(Central.Pendencias.Count);
        if (!cascaPronta || Casca.CoreWebView2 == null) return;
        var json = JsonSerializer.Serialize(Estado(), Formato);
        if (json != ultimo) Casca.CoreWebView2.PostWebMessageAsJson(ultimo = json);
        Acomodar();
    }

    private async void Receber(string json)
    {
        try { await Atender(JsonDocument.Parse(json).RootElement); }
        catch (Exception e) when (e is not OutOfMemoryException) { Central.Aviso = $"Algo falhou aqui no app: {e.Message}"; Publicar(); }
    }

    private async Task Atender(JsonElement m)
    {
        string T(string nome) => m.GetProperty(nome).GetString() ?? "";
        Guid Id(string nome = "id") => m.TryGetProperty(nome, out var v) && v.ValueKind == JsonValueKind.String && v.TryGetGuid(out var g) ? g : default;
        bool Sim(string nome) => m.GetProperty(nome).GetBoolean();
        var sessao = Central.Sessoes.GetValueOrDefault(Id());
        switch (T("acao"))
        {
            case "pronto": cascaPronta = true; ultimo = ""; palcos = []; Publicar(); break;
            case "palcos":
                palcos = m.GetProperty("lista").EnumerateArray().Where(p => p.GetProperty("id").TryGetGuid(out _))
                    .ToDictionary(p => p.GetProperty("id").GetGuid(), p => new Rectangle(p.GetProperty("x").GetInt32(), p.GetProperty("y").GetInt32(), p.GetProperty("l").GetInt32(), p.GetProperty("a").GetInt32()));
                Acomodar();
                break;
            case "ir": Central.Ir(Enum.Parse<Tela>(T("tela"), true), Id()); break;
            case "adicionar": Central.Adicionar(); break;
            case "inicio": sessao?.IrParaInicio(); break;
            case "recarregar": sessao?.Recarregar(); break;
            case "retomar": Central.Pausar(Id(), false); break;
            case "mover": Central.Mover(Id(), Id("antesDe") is var a && a == default ? null : a); break;
            case "cor": Central.MudarCor(Id(), T("cor")); modal = null; Publicar(); break;
            case "remover": modal = null; await Central.Remover(Id()); break;
            case "alternar": if (!Central.ForaDoDisparo.Remove(Id())) Central.ForaDoDisparo.Add(Id()); Publicar(); break;
            case "disparar": await Central.Disparar(T("texto"), Sim("apertar")); break;
            case "limparEntregas": Central.LimparEntregas(); break;
            case "decidir": await Decidir(T("chave"), T("opcao")); break;
            case "ajuste":
                if (T("chave") == "leitura") Central.Ajustes.Leitura = Sim("valor"); else Central.Ajustes.Avisos = Sim("valor");
                Central.Ajustes.Gravar(); Publicar(); break;
            case "fechar": (modal, Central.Aviso, Atualizador.Aviso, Atualizador.Perguntando) = (null, null, null, false); Publicar(); break;
            case "atualizar": await Atualizador.Atualizar(); break;
            case "menuDoAgente": MenuDoAgente(Id(), Ponto(m)); break;
            case "menuDoApp": MenuDoApp(Ponto(m)); break;
            case "menuDoEnvio": Lista(("Só preencher, sem enviar", () => Casca.CoreWebView2.PostWebMessageAsJson("""{"tipo":"preencher"}"""))).Show(Casca, Ponto(m), ToolStripDropDownDirection.AboveLeft); break;
        }
    }

    private static Point Ponto(JsonElement m) => new(m.GetProperty("x").GetInt32(), m.GetProperty("y").GetInt32());

    /// Só aperta o botão do pedido que está na tela agora.
    private async Task Decidir(string chave, string opcao)
    {
        if (Central.Pendencias.FirstOrDefault(p => p.Id == chave) is not { } p || decisoes.GetValueOrDefault(chave).Ocupado) return;
        decisoes[chave] = (true, null);
        Publicar();
        var erro = await p.Sessao.Decidir(p.Pedido.Id, opcao);
        if (erro == null) decisoes.Remove(chave); else decisoes[chave] = (false, erro);
        Publicar();
    }

    // ---------- Menus e atalhos ----------

    // Nativos: um menu desenhado na casca ficaria por baixo das páginas.
    private void MenuDoAgente(Guid id, Point onde)
    {
        if (Central.Contas.FirstOrDefault(c => c.Id == id) is not { } conta) return;
        Lista(
            ("Mudar cor…", () => Abrir("cor", id)),
            (conta.Pausada ? "Retomar" : "Pausar", () => Central.Pausar(id, !conta.Pausada)),
            ("Copiar diagnóstico da página", async () =>
            {
                if (!Central.Sessoes.TryGetValue(id, out var s)) return;
                var texto = await s.Diagnostico();
                try { Clipboard.SetText(texto); Central.Aviso = "Diagnóstico copiado. Traz a estrutura da página, sem o texto das conversas. Cole onde for pedir um ajuste."; }
                catch (ExternalException) { Central.Aviso = "Outro programa está usando a área de transferência. Tente de novo."; }
                Publicar();
            }),
            ("", null),
            ("Remover…", () => Abrir("remover", id))).Show(Casca, onde);
    }

    private void MenuDoApp(Point onde) => Lista(
        ("Ajustes…", () => Abrir("ajustes")),
        ("Buscar atualização…", () => _ = Atualizador.Procurar(pedido: true)),
        ($"Versão {Atualizador.Atual}", null),
        ("", null),
        ("Sair", Sair)).Show(Casca, onde);

    private void Abrir(string tipo, Guid id = default) { modal = (tipo, id); Publicar(); }

    /// Texto vazio é um traço; ação nula é uma linha só para ler.
    private static ContextMenuStrip Lista(params (string Texto, Action? Acao)[] itens)
    {
        var m = new ContextMenuStrip { Renderer = new Desenho(), Font = new Font("Segoe UI", 9.5F), ShowImageMargin = false, BackColor = Color.White, Padding = new(4) };
        foreach (var (texto, acao) in itens)
            m.Items.Add(texto == "" ? new ToolStripSeparator() : new ToolStripMenuItem(texto, null, (_, _) => acao?.Invoke()) { Enabled = acao != null, Padding = new(6, 5, 6, 5), ForeColor = Color.FromArgb(0x1D, 0x1D, 0x1F) });
        m.HandleCreated += (_, _) => { var redondo = 3; _ = DwmSetWindowAttribute(m.Handle, 33, ref redondo, 4); };
        return m;
    }

    private sealed class Desenho() : ToolStripProfessionalRenderer(new Claras()) { }

    private sealed class Claras : ProfessionalColorTable
    {
        private static readonly Color Realce = Color.FromArgb(0xEC, 0xEC, 0xEF);
        public override Color MenuItemSelected => Realce;
        public override Color MenuItemBorder => Realce;
        public override Color MenuBorder => Color.FromArgb(0xD9, 0xD9, 0xDE);
        public override Color ToolStripDropDownBackground => Color.White;
        public override Color SeparatorDark => Color.FromArgb(0xE5, 0xE5, 0xEA);
        public override Color SeparatorLight => Color.White;
    }

    private void Atalho(object? _, KeyEventArgs e)
    {
        Action? acao = e.KeyData switch
        {
            Keys.Control | Keys.N => () => Central.Adicionar(),
            Keys.Control | Keys.D0 => () => Central.Ir(Tela.Mural),
            Keys.Control | Keys.Shift | Keys.A => () => Central.Ir(Tela.Aprovacoes),
            Keys.Control | Keys.Shift | Keys.M => () => { foco++; Casca.Focus(); Central.Ir(Tela.Mural); },
            Keys.Control | Keys.R or Keys.F5 => () =>
            {
                if (Central.Tela == Tela.Agente) Central.Sessoes[Central.Aberto].Recarregar();
                else foreach (var s in Central.Sessoes.Values) s.Recarregar();
            },
            >= (Keys.Control | Keys.D1) and <= (Keys.Control | Keys.D9) => () =>
            {
                var i = (int)(e.KeyCode - Keys.D1);
                if (i < Central.Contas.Count) Central.Ir(Tela.Agente, Central.Contas[i].Id);
            },
            _ => null,
        };
        if (acao == null) return;
        e.Handled = true;
        acao();
    }

    // ---------- Número no ícone da barra de tarefas ----------

    private int emblema;

    private void Emblema(int n)
    {
        if (n == emblema || !IsHandleCreated) return;
        emblema = n;
        icone.Text = n == 0 ? "Central Muse" : n == 1 ? "Central Muse: 1 pedido" : $"Central Muse: {n} pedidos";
        nint desenho = 0;
        if (n > 0)
        {
            using var b = new Bitmap(32, 32);
            using (var g = Graphics.FromImage(b))
            using (var f = new Font("Segoe UI", n > 9 ? 15 : 18, FontStyle.Bold, GraphicsUnit.Pixel))
            using (var meio = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center })
            {
                g.SmoothingMode = System.Drawing.Drawing2D.SmoothingMode.AntiAlias;
                g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.AntiAlias;
                g.FillEllipse(Brushes.OrangeRed, 1, 1, 30, 30);
                g.DrawString(n > 99 ? "99" : n.ToString(), f, Brushes.White, new RectangleF(0, 1, 32, 32), meio);
            }
            desenho = b.GetHicon();
        }
        // Sem barra de tarefas (sessão remota, por exemplo) não há onde desenhar.
        try { ((ITaskbarList3)new BarraDeTarefas()).SetOverlayIcon(Handle, desenho, n > 0 ? icone.Text : ""); } catch (Exception e) when (e is COMException or InvalidCastException) { }
        if (desenho != 0) DestroyIcon(desenho);
    }

    protected override void Dispose(bool disposing)
    {
        if (disposing) { icone.Dispose(); fim.Cancel(); }
        base.Dispose(disposing);
    }

    [ComImport, Guid("56FDF344-FD6D-11d0-958A-006097C9A090")] private class BarraDeTarefas;

    [ComImport, Guid("ea1afb91-9e28-4b86-90e9-9e9f8a5eefaf"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface ITaskbarList3
    {
        // A ordem é a do sistema; só a última interessa.
        void HrInit(); void AddTab(nint h); void DeleteTab(nint h); void ActivateTab(nint h); void SetActiveAlt(nint h);
        void MarkFullscreenWindow(nint h, int cheia); void SetProgressValue(nint h, ulong feito, ulong total); void SetProgressState(nint h, int estado);
        void RegisterTab(nint aba, nint h); void UnregisterTab(nint aba); void SetTabOrder(nint aba, nint antes); void SetTabActive(nint aba, nint h, uint r);
        void ThumbBarAddButtons(nint h, uint n, nint b); void ThumbBarUpdateButtons(nint h, uint n, nint b); void ThumbBarSetImageList(nint h, nint l);
        void SetOverlayIcon(nint h, nint icone, [MarshalAs(UnmanagedType.LPWStr)] string descricao);
    }

    [DllImport("dwmapi.dll")] private static extern int DwmSetWindowAttribute(nint janela, int qual, ref int valor, int tamanho);
    [DllImport("user32.dll")] private static extern bool SetForegroundWindow(nint janela);
    [DllImport("user32.dll")] private static extern bool DestroyIcon(nint icone);
}
