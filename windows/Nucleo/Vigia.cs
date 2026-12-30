using System.Diagnostics;
using System.Security;
using System.Text;

namespace CentralMuse;

/// O Agendador de Tarefas roda o app, sem janela, de hora em hora, para avisar com ele fechado.
public static class Vigia
{
    public const string Argumento = "--verificar", Tarefa = "CentralMuse.Versoes";

    /// O desinstalador só existe ao lado de um app instalado.
    public static bool Instalado => File.Exists(Path.Combine(AppContext.BaseDirectory, "Desinstalar.exe"));

    public static string Receita(string programa, DateTime inicio) => $"""
        <?xml version="1.0" encoding="UTF-16"?>
        <Task version="1.2" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
          <RegistrationInfo><Description>Avisa quando há versão nova do Central Muse. Não envia nada sobre você.</Description></RegistrationInfo>
          <Triggers><TimeTrigger><Repetition><Interval>PT1H</Interval></Repetition><StartBoundary>{inicio:yyyy-MM-ddTHH:mm:ss}</StartBoundary></TimeTrigger></Triggers>
          <Principals><Principal id="Author"><LogonType>InteractiveToken</LogonType><RunLevel>LeastPrivilege</RunLevel></Principal></Principals>
          <Settings>
            <MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy>
            <DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries><StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>
            <StartWhenAvailable>true</StartWhenAvailable><RunOnlyIfNetworkAvailable>true</RunOnlyIfNetworkAvailable>
            <ExecutionTimeLimit>PT5M</ExecutionTimeLimit>
          </Settings>
          <Actions Context="Author"><Exec><Command>{SecurityElement.Escape(programa)}</Command><Arguments>{Argumento}</Arguments></Exec></Actions>
        </Task>
        """;

    /// Instala ou corrige a tarefa. Aberto de uma pasta solta, não instala.
    public static async Task Instalar()
    {
        if (!Instalado || Environment.ProcessPath is not { } programa) return;
        var (codigo, atual) = await Rodar("/Query", "/TN", Tarefa, "/XML");
        if (codigo == 0 && atual.Contains(SecurityElement.Escape(programa), StringComparison.OrdinalIgnoreCase)) return;
        var arquivo = Path.GetTempFileName();
        try
        {
            await File.WriteAllTextAsync(arquivo, Receita(programa, DateTime.Now.AddMinutes(5)), Encoding.Unicode);
            await Rodar("/Create", "/F", "/TN", Tarefa, "/XML", arquivo);
        }
        finally { File.Delete(arquivo); }
    }

    private static async Task<(int, string)> Rodar(params string[] argumentos)
    {
        using var p = Process.Start(new ProcessStartInfo(Path.Combine(Environment.SystemDirectory, "schtasks.exe"), argumentos)
        { CreateNoWindow = true, UseShellExecute = false, RedirectStandardOutput = true, RedirectStandardError = true })!;
        var saida = p.StandardOutput.ReadToEndAsync();
        _ = p.StandardError.ReadToEndAsync();
        await p.WaitForExitAsync();
        return (p.ExitCode, await saida);
    }

    /// O que a tarefa faz: procura, avisa e sai. O resultado da última ronda fica em `versoes.log`.
    public static async Task Verificar(string origem, string atual, string pasta)
    {
        string resultado;
        try
        {
            var nova = await Atualizador.Buscar(origem, atual);
            resultado = nova == null ? $"nada novo depois da {atual}" : $"versão {nova.Versao}: {(Avisos.Versao(nova.Versao, Ajustes.Ler(pasta)) ? "avisada" : "já avisada, ou o Windows não deixa avisar")}";
        }
        catch (Exception e) when (e is not OutOfMemoryException) { resultado = $"não consegui procurar: {e.Message}"; }
        try { Pastas.Gravar(Path.Combine(pasta, "versoes.log"), $"{DateTime.Now:yyyy-MM-dd HH:mm:ss} {resultado}{Environment.NewLine}"); } catch (IOException) { }
    }
}
