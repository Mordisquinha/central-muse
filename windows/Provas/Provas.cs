// Provas contra a página de ensaio local, num navegador WebView2 de verdade. No fim, só ABRE a página pública do Muse.
// Nada é digitado, clicado ou enviado no Muse de verdade.
using System.Collections.Concurrent;
using System.Diagnostics;
using System.Net;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using CentralMuse;
using Microsoft.Web.WebView2.WinForms;

static class Provas
{
    static readonly string temporaria = Directory.CreateTempSubdirectory("muse-provas-").FullName;
    static readonly ConcurrentDictionary<string, byte[]> publicado = new();
    static readonly List<Conta> aLimpar = [];
    static string fotos = "", ensaio = "", site = "";
    static Navegador navegador = null!;
    static Bastidor bastidor = null!;
    static int total, falhas;

    [STAThread]
    static int Main(string[] a)
    {
        Console.OutputEncoding = Encoding.UTF8;
        ensaio = a[0]; fotos = Directory.CreateDirectory(a[1]).FullName;
        ApplicationConfiguration.Initialize();
        Application.SetColorMode(SystemColorMode.Classic);
        Servir();
        var tudo = Stopwatch.StartNew();
        Application.Idle += Comecar;
        Application.Run();
        Console.WriteLine($"{total - falhas} de {total} provas passaram em {tudo.Elapsed.TotalSeconds:0} s");
        try { Directory.Delete(temporaria, true); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { }
        return falhas == 0 ? 0 : 1;

        async void Comecar(object? o, EventArgs e)
        {
            Application.Idle -= Comecar;
            try
            {
                navegador = await Navegador.Abrir(Path.Combine(temporaria, "navegador"));
                bastidor = new Bastidor();
                // Independentes entre si: rodam juntas. A janela vem depois, porque usa a tela e o teclado.
                await Task.WhenAll(Grupo(Mensagens), Grupo(Pedidos), Grupo(Cofres), Grupo(DozeContas), Grupo(Nomes), Grupo(Avatares), Grupo(Versoes), Grupo(MuseReal), Grupo(Endereços));
                await Grupo(NaTela);
                await Grupo(Atraso);
            }
            catch (Exception erro) { Prova("as provas rodaram até o fim", false, erro.ToString()); }
            Application.Exit();
        }
    }

    static async Task Grupo(Func<Task> g)
    {
        try { await g(); } catch (Exception e) { Prova($"grupo {g.Method.Name} rodou até o fim", false, e.ToString()); }
    }

    static void Prova(string nome, bool ok, object? detalhe = null)
    {
        total++;
        if (!ok) falhas++;
        Console.WriteLine($"{(ok ? "OK    " : "FALHOU")} {nome}{(ok ? "" : $" → {detalhe}")}");
    }

    static Task Espera(double s) => Task.Delay(TimeSpan.FromSeconds(s));

    static async Task<bool> Ate(Func<bool> pronto, double limite = 10)
    {
        var t = Stopwatch.StartNew();
        while (!pronto()) { if (t.Elapsed.TotalSeconds > limite) return false; await Task.Delay(20); }
        return true;
    }

    static void Servir()
    {
        var porta = Random.Shared.Next(41000, 50000);
        site = $"http://localhost:{porta}";
        var s = new HttpListener { Prefixes = { site + "/" } };
        s.Start();
        _ = Task.Run(async () =>
        {
            while (true)
            {
                var c = await s.GetContextAsync();
                var caminho = c.Request.Url!.AbsolutePath;
                var corpo = caminho == "/index.html" ? File.ReadAllBytes(Path.Combine(ensaio, "index.html")) : publicado.GetValueOrDefault(caminho);
                c.Response.StatusCode = corpo == null ? 404 : 200;
                c.Response.ContentType = caminho.EndsWith(".html") ? "text/html" : "application/octet-stream";
                try { c.Response.OutputStream.Write(corpo ?? []); c.Response.Close(); } catch (HttpListenerException) { }
            }
        });
    }

    static Endereco Ensaio(string consulta) => new($"{site}/index.html?{consulta}", "localhost");

    static async Task<Sessao> Abrir(string consulta, Guid? id = null, string? avatares = null)
    {
        var s = new Sessao(id ?? Guid.NewGuid(), Ensaio(consulta), navegador, bastidor, avatares ?? Path.Combine(temporaria, "avatares"));
        s.Abrir();
        await Pronta(s);
        return s;
    }

    static async Task Pronta(Sessao s)
    {
        for (var i = 0; i < 200; i++)
        {
            await Espera(0.1);
            await s.Ler();
            if (s.Situacao is not (Situacao.Carregando or Situacao.Desconhecida)) return;
        }
    }

    static async Task<string> Js(Sessao s, string codigo) =>
        JsonSerializer.Deserialize<JsonElement>(await s.Pagina!.CoreWebView2.ExecuteScriptAsync($"(() => {{ {codigo} }})()")).ToString();
    static Task<string> Registro(Sessao s) => Js(s, "return registro.join(' ; ')");

    static async Task Mensagens()
    {
        const string texto = "Olá, agente!\nSegunda linha com \"aspas\" e `crase` ${x} 🎉";
        static string Junto(string t) => string.Join(' ', t.Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries));
        foreach (var campo in new[] { "textarea", "editavel" })
        {
            var s = await Abrir($"campo={campo}");
            Prova($"status pronto ({campo})", s.Situacao == Situacao.Pronto, s.Situacao);
            var e = await s.Entregar(texto, true);
            Prova($"envia uma vez só ({campo})", e == Entrega.Enviado, e.Texto);
            var r = await Registro(s);
            Prova($"texto chega inteiro ({campo})", Junto(r) == Junto("enviou: " + texto), r);
        }
        var p = await Abrir("campo=textarea");
        Prova("só preencher não envia", await p.Entregar("só preencher", false) == Entrega.Preenchido && await Registro(p) == "");
        var d = await Abrir("rascunho");
        var ed = await d.Entregar("novo", true);
        var resto = await Js(d, "return document.querySelector('form textarea').value");
        Prova("rascunho é preservado", ed.Tipo == Resultado.NaoEnviado && resto == "texto que eu já tinha escrito" && await Registro(d) == "", resto);
        Prova("sem botão, avisa em vez de fingir", (await (await Abrir("sembotao")).Entregar("oi", true)).Tipo == Resultado.NaoEnviado);
        var em = await Abrir("emperra");
        var eem = await em.Entregar("oi", true);
        var rem = await Registro(em);
        Prova("sem confirmação, diz incerto e não repete", eem.Tipo == Resultado.Incerto && rem == "enviou: oi", $"{eem.Texto} / {rem}");
        Prova("status trabalhando", (await Abrir("trabalhando")).Situacao == Situacao.Trabalhando);
    }

    static async Task Pedidos()
    {
        var s = await Abrir("pedidos&iscas");
        Prova("acha 2 pedidos e ignora 3 iscas", s.Pedidos.Select(p => p.Titulo).SequenceEqual(["Enviar e-mail para fornecedor", "Comprar passagem de teste"]), s.Pedidos.Count);
        for (var i = 0; i < 5; i++) await s.Ler();
        Prova("ler nunca aperta nada", await Registro(s) == "");
        var p = s.Pedidos[0];
        Prova("marca o 'sempre' como diferente", p.Opcoes.Where(o => o.Sempre).Select(o => o.Rotulo).SequenceEqual(["Sempre permitir"]));
        var erro = await s.Decidir(p.Id, "Permitir uma vez");
        var r = await Registro(s);
        Prova("aprova só o pedido certo", erro == null && r == "Permitir uma vez: Enviar e-mail para fornecedor", r);
        Prova("segundo clique no mesmo pedido é recusado", await s.Decidir(p.Id, "Permitir uma vez") != null && await Registro(s) == r);

        var v = await Abrir("pedidos");
        var lido = v.Pedidos[0];
        await Js(v, "document.querySelector('.c p').textContent = 'Assunto: OUTRO'");
        Prova("pedido que mudou na tela não é aprovado", await v.Decidir(lido.Id, "Permitir uma vez") != null && await Registro(v) == "");
        var g = await Abrir("iguais");
        Prova("pedidos iguais são ambíguos", g.Pedidos.Count == 2 && g.Pedidos.All(x => x.Ambiguo), g.Pedidos.Count);
        Prova("ambíguo não é apertado", await g.Decidir(g.Pedidos[0].Id, "Aprovar") != null && await Registro(g) == "");
        Prova("a página não enxerga a ponte", await Js(g, "return typeof globalThis.__ponte") == "undefined");
    }

    static async Task Cofres()
    {
        Guid a = Guid.NewGuid(), b = Guid.NewGuid();
        var sa = await Abrir("entrar", a); var sb = await Abrir("entrar", b);
        Prova("sem login pede para entrar e não lê botões", sa.Situacao == Situacao.Entrar && sa.Pedidos.Count == 0, sa.Situacao);
        await Js(sa, "document.cookie='sessao=1; max-age=86400'; localStorage.x='a'");
        sa.Recarregar(); sb.Recarregar();
        await Espera(0.8); await Pronta(sa); await Pronta(sb);
        Prova("login de uma conta não vaza para outra", sa.Situacao == Situacao.Pronto && sb.Situacao == Situacao.Entrar, $"{sa.Situacao} {sb.Situacao}");
        sa.Pausar();
        await Espera(1);
        var volta = await Abrir("entrar", a);
        Prova("login continua depois de fechar a página", volta.Situacao == Situacao.Pronto && await Js(volta, "return localStorage.x ?? 'vazio'") == "a", volta.Situacao);
        // O perfil de uma conta pausada também precisa sumir.
        volta.Pausar();
        await Espera(1);
        Prova("remover apaga o login da conta", await volta.ApagarLogin());
        // O WebView2 termina de apagar depois que a página morre.
        var pasta = Path.Combine(temporaria, "navegador", "EBWebView", volta.Perfil);
        Prova("a pasta do login sai do disco", await Ate(() => !File.Exists(Path.Combine(pasta, "Network", "Cookies")), 20), pasta);
    }

    static async Task DozeContas()
    {
        var arquivo = Path.Combine(temporaria, "doze.json");
        var livro = new LivroDeContas(arquivo);
        var c = new Central(livro, Ensaio("pedidos"), navegador, bastidor, Path.Combine(temporaria, "doze"), new Ajustes());
        for (var i = 1; i <= 12; i++) c.Adicionar($"Ensaio {i}");
        await Task.WhenAll(c.Sessoes.Values.Select(Pronta));
        Prova("12 contas abertas juntas", c.Sessoes.Values.All(s => s.Situacao == Situacao.Pronto));
        Prova("cada conta nova recebe outra cor", c.Contas.Select(x => x.Cor).Distinct().Count() == 12);
        Prova("caixa única junta os pedidos de todas", c.Pendencias.Count == 24, c.Pendencias.Count);
        foreach (var x in c.Contas.Skip(3)) c.ForaDoDisparo.Add(x.Id);
        await c.Disparar("mensagem de ensaio", true);
        var recebidas = 0;
        foreach (var s in c.Sessoes.Values) if (await Registro(s) == "enviou: mensagem de ensaio") recebidas++;
        Prova("envio vai só para os 3 escolhidos", recebidas == 3 && c.Entregas.Count == 3 && c.Entregas.Values.All(e => e == Entrega.Enviado), recebidas);
        Prova("lista de contas volta do disco", livro.Ler().Count == 12);
        c.Mover(c.Contas[11].Id, c.Contas[0].Id); c.Mover(c.Contas[1].Id, null);
        Prova("reordenar fica gravado", livro.Ler().Select(x => x.Nome).SequenceEqual(["Ensaio 12", .. Enumerable.Range(2, 10).Select(i => $"Ensaio {i}"), "Ensaio 1"]), string.Join(',', livro.Ler().Select(x => x.Nome)));
        await c.Remover(c.Contas[0].Id);
        Prova("remover tira da lista e do disco", c.Contas.Count == 11 && livro.Ler().Count == 11 && c.Aviso == null, c.Aviso);
        foreach (var s in c.Sessoes.Values) s.Pausar();
        File.WriteAllText(arquivo, "isto não é json");
        var ruim = new Central(livro, Ensaio(""), navegador, bastidor, temporaria, new Ajustes());
        ruim.Adicionar("x");
        Prova("lista ilegível não é sobrescrita", File.ReadAllText(arquivo) == "isto não é json" && ruim.Aviso != null);
        foreach (var s in ruim.Sessoes.Values) s.Pausar();
        var doMac = JsonSerializer.Deserialize<List<Conta>>("""[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","nome":"Lasanha","cor":"#12AB9F","pausada":true}]""")!;
        Prova("24 cores, cor própria e o mesmo formato do Mac", Cores.Tabela.Length == 24 && Cores.Hex(doMac[0].Cor) == "#12AB9F" && doMac[0].Pausada && !Cores.Valida("#12AB9") && !Cores.Valida("url(x)"));
    }

    static async Task Nomes()
    {
        var livro = new LivroDeContas(Path.Combine(temporaria, "nome.json"));
        var c = new Central(livro, Ensaio("nome=Lasanha"), navegador, bastidor, Path.Combine(temporaria, "nomes"), new Ajustes());
        var conta = c.Adicionar();
        var s = c.Sessoes[conta.Id];
        Prova("agente entra sem pedir nome", conta.Nome == Conta.SemNome);
        await Pronta(s);
        Prova("nome vem do Muse e fica gravado", conta.Nome == "Lasanha" && livro.Ler()[0].Nome == "Lasanha", conta.Nome);
        foreach (var (texto, situacao, estado) in new[] { ("está processando", Situacao.Trabalhando, "Está processando"), ("Conectado", Situacao.Pronto, "Pronto"), ("Inativo", Situacao.Inativo, "Inativo"), ("Limite atingido", Situacao.Pronto, "Limite atingido"), ("", Situacao.Pronto, "Pronto") })
        {
            await Js(s, $"mudarEstado('{texto}')");
            await s.Ler();
            Prova($"etiqueta '{texto}' vira '{estado}'", s.Situacao == situacao && s.Estado == estado, $"{s.Situacao} {s.Estado}");
        }
        s.EsquecerLeitura();
        Prova("leitura desligada esquece o que leu", s.Situacao == Situacao.Desconhecida && s.Atividade == null);
        s.Pausar();
    }

    static async Task Avatares()
    {
        var pasta = Path.Combine(temporaria, "avatar");
        var s = await Abrir("avatar", avatares: pasta);
        string Conteudo() => s.Avatar is { } a && File.Exists(a) ? File.ReadAllText(a) : "nada";
        Prova("avatar da página é guardado", await Ate(() => Conteudo() == "avatar-de-ensaio-1"), Conteudo());
        Prova("agente fora da tela continua desenhando a página", await Js(s, "return document.visibilityState") == "visible");
        var quadros = await s.Pagina!.CoreWebView2.CallDevToolsProtocolMethodAsync("Runtime.evaluate", """{"expression":"new Promise(p=>{let n=0;const f=()=>{n++;requestAnimationFrame(f)};f();setTimeout(()=>p(n),1000)})","awaitPromise":true,"returnByValue":true}""");
        var n = JsonDocument.Parse(quadros).RootElement.GetProperty("result").GetProperty("value").GetInt32();
        Prova("fora da tela, a página segue animando", n > 10, n);
        await Js(s, "trocarAvatar('avatar-de-ensaio-2')");
        await s.Ler();
        Prova("avatar troca quando a página troca, sem acumular", await Ate(() => Conteudo() == "avatar-de-ensaio-2" && Directory.GetFiles(pasta).Length == 1), Conteudo());
        Prova("avatar aparece já na abertura", new Sessao(s.Id, Endereco.Muse, navegador, bastidor, pasta).Avatar == s.Avatar);
        s.ApagarAvatar(); s.Pausar();
        Prova("remover apaga o avatar", Directory.GetFiles(pasta).Length == 0);
    }

    static Task Endereços()
    {
        var m = Endereco.Muse;
        Prova("a ponte só entra em https do Muse", m.PermitePonte("https://muse.ai/x") && m.PermitePonte("https://agent.meta.ai/") && !m.PermitePonte("http://muse.ai/") && !m.PermitePonte("https://muse.ai.golpe.com/") && !m.PermitePonte("https://auth.meta.com/") && !m.PermitePonte(null));
        Prova("só esquemas de página navegam", Sessao.EsquemaPermitido("https://a.b") && Sessao.EsquemaPermitido("about:blank") && !Sessao.EsquemaPermitido("hatch://x") && !Sessao.EsquemaPermitido("file:///c:/x") && !Sessao.EsquemaPermitido("javascript:alert(1)"));
        Prova("janela de login só para endereços da Meta", Sessao.DaMeta("auth.meta.com") && Sessao.DaMeta("facebook.com") && !Sessao.DaMeta("naometa.com") && !Sessao.DaMeta("meta.com.golpe.io"));
        return Task.CompletedTask;
    }

    static async Task Versoes()
    {
        static string Release(string tag, bool previa = false, string? resumo = null, string nome = Atualizador.Pacote, string url = "x") =>
            JsonSerializer.Serialize(new { tag_name = tag, draft = false, prerelease = previa, assets = new[] { new { name = "Central-Muse.apk", url = "y", digest = (string?)null }, new { name = nome, url, digest = (string?)(resumo ?? "sha256:" + new string('a', 64)) } } });
        Prova("versão maior é anunciada", Atualizador.Ler(Release("v1.10"), "1.9")?.Versao == "1.10");
        Prova("mesma versão, anterior, prévia, sem impressão digital ou sem arquivo do Windows não são",
            Atualizador.Ler(Release("v1.1"), "1.1") == null && Atualizador.Ler(Release("v1.0"), "1.1") == null && Atualizador.Ler(Release("v2.0", true), "1.1") == null
            && Atualizador.Ler(Release("v2.0", resumo: "x"), "1.1") == null && Atualizador.Ler(Release("v2.0", nome: "Central-Muse-Mac.zip"), "1.1") == null);
        var receita = System.Xml.Linq.XDocument.Parse(Vigia.Receita(@"C:\a & b\x.exe", DateTime.Now)).ToString();
        Prova("tarefa roda o app com --verificar de hora em hora", receita.Contains("<Interval>PT1H</Interval>") && receita.Contains("<Arguments>--verificar</Arguments>") && receita.Contains("a &amp; b"));

        // Um instalador de mentira, publicado num servidor local. Nada é executado.
        var origem = site + "/repo"; var falso = Encoding.UTF8.GetBytes("não sou um instalador");
        publicado["/repo/releases/assets/1"] = falso;
        void Anunciar(string resumo) => publicado["/repo/releases/latest"] = Encoding.UTF8.GetBytes(Release("v2.0", resumo: "sha256:" + resumo, url: origem + "/releases/assets/1"));
        var concluiu = false;
        var a = new Atualizador(origem, "1.0", Path.Combine(temporaria, "baixados")) { Concluir = _ => concluiu = true };
        Anunciar(new string('0', 64));
        await a.Procurar();
        Prova("versão nova pergunta antes de instalar", a.Nova?.Versao == "2.0" && a.Perguntando && !concluiu);
        await a.Atualizar();
        Prova("arquivo diferente do publicado não entra", !concluiu && a.Aviso?.Contains("diferente") == true, a.Aviso);
        Anunciar(Convert.ToHexStringLower(SHA256.HashData(falso)));
        await a.Procurar(); await a.Atualizar();
        Prova("arquivo certo que não é o Central Muse também não", !concluiu && a.Aviso?.Contains("não é a versão anunciada") == true, a.Aviso);
        Prova("nada publicado não é erro", await Atualizador.Buscar(origem + "-nada", "1.0") == null);
        var fora = new Atualizador(origem, "1.0", temporaria);
        publicado["/repo/releases/latest"] = Encoding.UTF8.GetBytes(Release("v3.0", url: "https://outro.example/x.exe"));
        await fora.Procurar(); await fora.Atualizar();
        Prova("endereço fora do repositório é recusado", fora.Aviso?.Contains("Endereço inesperado") == true, fora.Aviso);
    }

    static async Task MuseReal()
    {
        var s = new Sessao(Guid.NewGuid(), Endereco.Muse, navegador, bastidor, temporaria);
        s.Abrir();
        for (var i = 0; i < 200 && s.Situacao != Situacao.Entrar; i++) { await Espera(0.2); await s.Ler(); }
        Prova("muse.ai abre no WebView2 e é lido como 'Precisa entrar'", s.Situacao == Situacao.Entrar, $"{s.Situacao} {s.MotivoDaFalha} {s.Pagina?.Source}");
        await using (var f = File.Create(Path.Combine(fotos, "muse-publico.png")))
            await s.Pagina!.CoreWebView2.CapturePreviewAsync(Microsoft.Web.WebView2.Core.CoreWebView2CapturePreviewImageFormat.Png, f);
        s.Pausar();
    }

    // ---------- Na tela ----------

    static Janela NovaJanela(string nome, string consulta, int contas, bool bandeja = false)
    {
        var avatares = Path.Combine(temporaria, nome);
        var c = new Central(new LivroDeContas(Path.Combine(temporaria, nome + ".json")), Ensaio(consulta), navegador, bastidor, avatares, Ajustes.Ler(Path.Combine(temporaria, nome)));
        for (var i = 0; i < contas; i++) c.Adicionar($"Ensaio {(char)('A' + i)}");
        c.Ir(Tela.Mural);
        return new Janela(c, new Atualizador(site + "/nada", "1.1", temporaria), navegador, bastidor, avatares, bandeja);
    }

    static async Task<T> NaCasca<T>(Janela j, string codigo) =>
        JsonSerializer.Deserialize<T>(await j.Casca.CoreWebView2.ExecuteScriptAsync(codigo))!;

    static void Fotografar(Form j, string nome)
    {
        var r = j.RectangleToScreen(j.ClientRectangle) is var c ? Rectangle.Intersect(new(j.Left, j.Top, j.Width, j.Height), SystemInformation.VirtualScreen) : default;
        using var b = new Bitmap(r.Width, r.Height);
        using (var g = Graphics.FromImage(b)) g.CopyFromScreen(r.Location, default, r.Size);
        b.Save(Path.Combine(fotos, nome + ".png"));
    }

    static async Task NaTela()
    {
        Prova("o Windows desta prova está no escuro", (int?)Microsoft.Win32.Registry.GetValue(@"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize", "AppsUseLightTheme", 1) == 0);
        var vazia = NovaJanela("vazia", "", 0);
        vazia.Bounds = Tamanho(1200, 780);
        vazia.Show();
        await Espera(3);
        Prova("sem contas, convida a adicionar", await NaCasca<bool>(vazia, "!document.getElementById('vazia').hidden"));
        Fotografar(vazia, "vazia");
        vazia.Encerrar();

        var j = NovaJanela("tela", "pedidos&nome=&avatar", 3, bandeja: true);
        var central = j.Central;
        // Nome vazio na página: os apelidos do ensaio ficam.
        j.Bounds = Tamanho(1320, 840);
        j.Show();
        await Task.WhenAll(central.Sessoes.Values.Select(Pronta));
        await Espera(2.5);
        var paginas = central.Contas.Select(c => central.Sessoes[c.Id].Pagina!).ToArray();

        async Task<bool> NoLugar()
        {
            // O retângulo que a casca desenhou e o da página de verdade precisam ser o mesmo.
            var palcos = await NaCasca<JsonElement[]>(j, "[...document.querySelectorAll('main>section:not([hidden]) .palco')].filter(p=>p.dataset.id).map(p=>{const r=p.getBoundingClientRect(),d=devicePixelRatio;return {id:p.dataset.id,x:r.left*d,y:r.top*d,l:r.width*d,a:r.height*d}})");
            return palcos.Length > 0 && palcos.All(p =>
            {
                var b = central.Sessoes[p.GetProperty("id").GetGuid()].Pagina!;
                return b.Parent == j && Math.Abs(b.Left - p.GetProperty("x").GetDouble()) < 2 && Math.Abs(b.Top - p.GetProperty("y").GetDouble()) < 2
                    && Math.Abs(b.Width - p.GetProperty("l").GetDouble()) < 2 && Math.Abs(b.Height - p.GetProperty("a").GetDouble()) < 2;
            });
        }
        Prova("mural: cada página no seu cartão", await NoLugar(), string.Join(' ', paginas.Select(p => $"{p.Parent?.GetType().Name}:{p.Bounds}")));
        Prova("com o Windows no escuro, moldura e páginas ficam claras",
            !await NaCasca<bool>(j, "matchMedia('(prefers-color-scheme: dark)').matches") && await Js(central.Sessoes[central.Contas[0].Id], "return matchMedia('(prefers-color-scheme: dark)').matches") == "False");
        Fotografar(j, "mural");
        for (var i = 0; i < 3; i++) { central.Ir(Tela.Agente, central.Contas[i].Id); await Espera(0.4); central.Ir(Tela.Mural); await Espera(0.4); }
        Prova("vai e volta entre telas: páginas de volta aos cartões", await NoLugar());
        central.Ir(Tela.Agente, central.Contas[0].Id);
        await Espera(1);
        Prova("agente: página cheia, as outras nos bastidores", await NoLugar() && paginas[0].Width > 700 && paginas[1].Parent is Bastidor && paginas[2].Parent is Bastidor);
        Fotografar(j, "agente");
        j.Size = new(900, 640); await Espera(0.8);
        Prova("janela menor: a página acompanha", await NoLugar(), paginas[0].Bounds);
        j.Bounds = Tamanho(1320, 840); await Espera(0.5);
        central.Ir(Tela.Aprovacoes); await Espera(1.2);
        Prova("aprovações: 6 pedidos na caixa única, nenhuma página por cima", await NaCasca<int>(j, "document.querySelectorAll('.cartao').length") == 6 && paginas.All(p => p.Parent is Bastidor));
        Fotografar(j, "aprovacoes");
        await NaCasca<JsonElement>(j, "[...document.querySelector('.cartao').querySelectorAll('button')].find(b=>b.textContent==='Permitir uma vez').click()");
        await Ate(() => central.Pendencias.Count == 5);
        var apertos = 0;
        foreach (var s in central.Sessoes.Values) if (await Registro(s) == "Permitir uma vez: Enviar e-mail para fornecedor") apertos++;
        Prova("clicar em Permitir na moldura aperta um botão só, na página certa", apertos == 1 && central.Pendencias.Count == 5, $"{apertos} {central.Pendencias.Count}");

        central.Ir(Tela.Mural); await Espera(0.8);
        await NaCasca<JsonElement>(j, "(()=>{const t=document.getElementById('texto');t.value='bom dia de ensaio';t.dispatchEvent(new Event('input'));document.getElementById('enviar').click()})()");
        await Ate(() => central.Entregas.Count == 3 && central.Entregas.Values.All(e => e.Tipo != Resultado.Enviando));
        await Espera(0.3);
        Prova("mensagem escrita na moldura chega aos 3", central.Entregas.Values.All(e => e == Entrega.Enviado) && await NaCasca<string>(j, "document.getElementById('texto').value") == "");
        Fotografar(j, "enviado");

        // Arrastar o primeiro agente para baixo do último, com os eventos do próprio navegador.
        await NaCasca<JsonElement>(j, "(()=>{const l=[...document.querySelectorAll('#agentes .item')],d=new DataTransfer(),r=l[2].getBoundingClientRect(),o={bubbles:true,cancelable:true,dataTransfer:d,clientY:r.bottom-2};l[0].dispatchEvent(new DragEvent('dragstart',o));l[2].dispatchEvent(new DragEvent('dragover',o));l[2].dispatchEvent(new DragEvent('drop',o));l[0].dispatchEvent(new DragEvent('dragend',o))})()");
        await Espera(0.5);
        Prova("arrastar para o fim muda a ordem", string.Concat(central.Contas.Select(c => c.Nome[^1])) == "BCA" && await NaCasca<string>(j, "[...document.querySelectorAll('#agentes b')].map(b=>b.textContent.at(-1)).join('')") == "BCA", string.Join(',', central.Contas.Select(c => c.Nome)));

        // Teclado de verdade, com o foco dentro de uma página do agente.
        j.Mostrar();
        central.Ir(Tela.Agente, central.Contas[1].Id); await Espera(0.6);
        central.Sessoes[central.Contas[1].Id].Pagina!.Focus(); await Espera(0.4);
        SendKeys.SendWait("^+a"); await Espera(0.6);
        Prova("Ctrl+Shift+A abre as aprovações com o foco na página", central.Tela == Tela.Aprovacoes, central.Tela);
        SendKeys.SendWait("^2"); await Espera(0.6);
        Prova("Ctrl+2 abre o segundo agente", central.Tela == Tela.Agente && central.Aberto == central.Contas[1].Id, central.Tela);
        SendKeys.SendWait("^0"); await Espera(0.6);
        Prova("Ctrl+0 volta para todos", central.Tela == Tela.Mural, central.Tela);

        j.Close(); await Espera(0.8);
        Prova("fechar esconde a janela e os agentes seguem vivos", !j.Visible && !j.IsDisposed && paginas.All(p => p.Parent is Bastidor) && await Js(central.Sessoes[central.Contas[0].Id], "return document.visibilityState") == "visible");
        j.Mostrar(); await Espera(1);
        Prova("reabrir traz a janela com as páginas", j.Visible && await NoLugar());
        j.WindowState = FormWindowState.Minimized; await Espera(0.8);
        Prova("minimizada, os agentes seguem vivos", await Js(central.Sessoes[central.Contas[0].Id], "return document.visibilityState") == "visible");
        j.Mostrar(); await Espera(0.8);
        Prova("restaurar traz as páginas de volta", j.WindowState == FormWindowState.Normal && await NoLugar());

        await NaCasca<JsonElement>(j, "chrome.webview.postMessage({acao:'ajuste',chave:'avisos',valor:false})"); await Espera(0.3);
        Prova("ajuste fica gravado", !Ajustes.Ler(Path.Combine(temporaria, "tela")).Avisos);
        j.Atender("centralmuse:atualizar?senha-errada-de-um-site-qualquer"); await Espera(1);
        Prova("um site não consegue mandar atualizar", !j.Atualizador.Ocupado && j.Atualizador.Aviso != null, j.Atualizador.Aviso);
        await Espera(0.4);
        Prova("janelinha aberta tira as páginas da frente", paginas.All(p => p.Parent is Bastidor));
        Fotografar(j, "janelinha");
        await NaCasca<JsonElement>(j, "document.querySelector('.janela .cheio').click()"); await Espera(0.6);
        Prova("janelinha fechada devolve as páginas", await NoLugar());
        Prova("o app não acusou erro nenhum", central.Aviso == null, central.Aviso);
        j.Encerrar();
    }

    static void Encerrar(this Janela j)
    {
        foreach (var s in j.Central.Sessoes.Values) s.Pausar();
        j.Dispose();
    }

    /// A tela do servidor de provas pode ser menor que a janela pedida.
    static Rectangle Tamanho(int l, int a) { var t = Screen.PrimaryScreen!.WorkingArea; return new(t.Left, t.Top, Math.Min(l, t.Width), Math.Min(a, t.Height)); }

    /// Quanto a barra lateral demora para refletir uma troca na página, com três agentes nos bastidores e a leitura normal do app.
    static async Task Atraso()
    {
        var c = new Central(new LivroDeContas(Path.Combine(temporaria, "atraso.json")), Ensaio("nome=Lasanha&avatar"), navegador, bastidor, Path.Combine(temporaria, "atraso"), new Ajustes());
        for (var i = 0; i < 3; i++) c.Adicionar();
        using var fim = new CancellationTokenSource();
        _ = c.Acompanhar(fim.Token);
        var sessoes = c.Sessoes.Values.ToArray();
        await Task.WhenAll(sessoes.Select(Pronta));
        await Espera(2);
        async Task Medir(string nome, Func<int, string> codigo, Func<Sessao, int, string?, bool> chegou, double limite)
        {
            var tempos = new List<double>();
            for (var i = 0; i < 6; i++)
                await Task.WhenAll(sessoes.Select(async s =>
                {
                    await Espera(Random.Shared.NextDouble() * 1.5);
                    var antes = s.Avatar;
                    await Js(s, codigo(i));
                    var t = Stopwatch.StartNew();
                    if (await Ate(() => chegou(s, i, antes), 3)) tempos.Add(t.Elapsed.TotalSeconds);
                }));
            tempos.Sort();
            Prova($"{nome} acompanha a página: {tempos.Count} de 18, mediana {(tempos.Count > 0 ? tempos[tempos.Count / 2] : -1):0.00} s, pior {tempos.LastOrDefault(-1):0.00} s", tempos.Count == 18 && tempos[^1] < limite);
        }
        await Medir("status", i => $"mudarEstado('{(i % 2 == 0 ? "está processando" : "")}')", (s, i, _) => s.Situacao == (i % 2 == 0 ? Situacao.Trabalhando : Situacao.Pronto), 1.6);
        await Medir("avatar", i => $"trocarAvatar('v{i}-' + Math.random())", (s, _, antes) => s.Avatar != antes, 2);
        fim.Cancel();
        foreach (var s in sessoes) s.Pausar();
    }
}
