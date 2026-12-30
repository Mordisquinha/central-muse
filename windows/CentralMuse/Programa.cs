using System.IO.Pipes;
using System.Runtime.InteropServices;
using CentralMuse;

static class Programa
{
    /// O instalador também olha este nome, para saber quando o app saiu.
    private const string Unico = "CentralMuse.Aberto";

    [STAThread]
    private static void Main(string[] argumentos)
    {
        var atual = Atualizador.VersaoDe(typeof(Programa).Assembly);
        Avisos.Registrar();
        // Chamado pela tarefa agendada: procura, avisa e sai, sem janela.
        if (argumentos.Contains(Vigia.Argumento)) { Task.Run(() => Vigia.Verificar(Atualizador.OrigemPadrao, atual, Pastas.Dados)).Wait(); return; }

        var pedido = argumentos.FirstOrDefault(a => a.StartsWith(Avisos.Esquema, StringComparison.OrdinalIgnoreCase)) ?? "abrir";
        var tubo = $"{Unico}.{Environment.UserName}.{System.Diagnostics.Process.GetCurrentProcess().SessionId}";
        using var unico = new Mutex(false, Unico);
        // Reaberto pelo próprio app: espera o anterior terminar de sair.
        if (!Pegar(unico, argumentos.Contains("--esperar") ? 15000 : 0))
        {
            // Já está aberto: entrega o pedido a ele e sai.
            try
            {
                using var c = new NamedPipeClientStream(".", tubo, PipeDirection.Out, PipeOptions.CurrentUserOnly);
                c.Connect(5000);
                AllowSetForegroundWindow(-1);
                using var e = new StreamWriter(c);
                e.Write(pedido);
            }
            catch (Exception e) when (e is IOException or TimeoutException or UnauthorizedAccessException) { }
            return;
        }

        ApplicationConfiguration.Initialize();
        // Sempre claro, como no Mac e no Android, mesmo com o Windows no escuro.
        Application.SetColorMode(SystemColorMode.Classic);
        Application.Idle += Comecar;
        Application.Run();
        unico.ReleaseMutex();

        async void Comecar(object? o, EventArgs e)
        {
            Application.Idle -= Comecar;
            try
            {
                var ajustes = Ajustes.Ler(Pastas.Dados);
                var baixados = Path.Combine(Path.GetTempPath(), "Central Muse");
                // O instalador da troca anterior já fez o seu trabalho.
                try { if (Directory.Exists(baixados)) Directory.Delete(baixados, true); } catch (Exception f) when (f is IOException or UnauthorizedAccessException) { }
                var navegador = await Navegador.Abrir(Path.Combine(Pastas.Dados, "navegador"));
                var bastidor = new Bastidor();
                var avatares = Path.Combine(Pastas.Dados, "avatares");
                var central = new Central(new LivroDeContas(Path.Combine(Pastas.Dados, "contas.json")), Endereco.Muse, navegador, bastidor, avatares, ajustes);
                var atualizador = new Atualizador(Atualizador.OrigemPadrao, atual, baixados);
                var janela = new Janela(central, atualizador, navegador, bastidor, avatares);
                atualizador.Concluir = instalador => { Atualizador.Instalar(instalador); janela.Sair(); };
                janela.Show();
                _ = Ouvir(tubo, janela);
                if (pedido != "abrir") janela.Atender(pedido);
                await Vigia.Instalar();
                await Task.Delay(3000);
                while (true)
                {
                    await atualizador.Procurar();
                    if (atualizador.Nova is { } nova && Form.ActiveForm == null) Avisos.Versao(nova.Versao, ajustes);
                    await Task.Delay(TimeSpan.FromHours(1));
                }
            }
            catch (Exception erro) when (erro is not OutOfMemoryException)
            {
                MessageBox.Show($"O Central Muse não conseguiu abrir.\n\n{erro.Message}\n\nSe o aviso falar em WebView2, instale-o em https://go.microsoft.com/fwlink/p/?LinkId=2124703", "Central Muse", MessageBoxButtons.OK, MessageBoxIcon.Error);
                Application.Exit();
            }
        }
    }

    private static bool Pegar(Mutex m, int espera)
    {
        // Abandonado: o app anterior caiu. A vez é nossa do mesmo jeito.
        try { return m.WaitOne(espera); } catch (AbandonedMutexException) { return true; }
    }

    private static async Task Ouvir(string tubo, Janela janela)
    {
        while (!janela.IsDisposed)
        {
            try
            {
                using var s = new NamedPipeServerStream(tubo, PipeDirection.In, 1, PipeTransmissionMode.Byte, PipeOptions.CurrentUserOnly | PipeOptions.Asynchronous);
                await s.WaitForConnectionAsync();
                using var l = new StreamReader(s);
                var pedido = new char[200];
                janela.Atender(new string(pedido, 0, await l.ReadBlockAsync(pedido)));
            }
            catch (IOException) { await Task.Delay(500); }
        }
    }

    [DllImport("user32.dll")] private static extern bool AllowSetForegroundWindow(int processo);
}
