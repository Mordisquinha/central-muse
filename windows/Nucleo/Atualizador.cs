using System.Diagnostics;
using System.Net;
using System.Reflection;
using System.Security.Cryptography;
using System.Text.Json;
using System.Text.RegularExpressions;

namespace CentralMuse;

public sealed record Nova(string Versao, string Endereco, string Resumo);

/// Procura versão nova, baixa, confere e roda o instalador.
/// Lê, sem chave nenhuma, as releases do repositório público.
public sealed partial class Atualizador(string origem, string atual, string pasta)
{
    public const string Pacote = "Central-Muse-Windows.exe";

    /// Escolhida na montagem. O app publicado só conhece o repositório público.
    public static readonly string OrigemPadrao =
        typeof(Atualizador).Assembly.GetCustomAttributes<AssemblyMetadataAttribute>().First(a => a.Key == "Origem").Value!;

    /// "1.1.0.0" vira "1.1"; "1.1.2.0", "1.1.2".
    public static string VersaoDe(Assembly app) => Curta(app.GetName().Version ?? new(0, 0));
    private static string Curta(Version v) => v.Build > 0 ? $"{v.Major}.{v.Minor}.{v.Build}" : $"{v.Major}.{v.Minor}";

    public string Atual => atual;
    public Nova? Nova { get; private set; }
    public bool Ocupado { get; private set; }
    public bool Perguntando { get; set; }
    public string? Aviso { get; set; }
    public event Action? Mudou;
    /// O que fazer com o instalador conferido.
    public Action<string> Concluir { get; set; } = _ => { };

    /// Com `pedido`, a pessoa clicou e sempre recebe resposta.
    public async Task Procurar(bool pedido = false, bool perguntar = true)
    {
        if (Ocupado) return;
        try
        {
            var achada = await Buscar(origem, atual);
            // Pergunta uma vez por versão; o botão na barra lateral fica.
            if (perguntar && achada != null && (achada != Nova || pedido)) Perguntando = true;
            Nova = achada;
            if (achada == null && pedido) Aviso = $"Você já tem a versão mais recente ({atual}).";
        }
        catch (Exception e) when (e is HttpRequestException or TaskCanceledException or Falha or JsonException)
        {
            if (pedido) Aviso = "Não consegui procurar. " + (e is Falha ? e.Message : "Confira a internet deste PC.");
        }
        Mudou?.Invoke();
    }

    public async Task Atualizar()
    {
        if (Nova is not { } nova || Ocupado) return;
        (Ocupado, Perguntando) = (true, false);
        Mudou?.Invoke();
        try
        {
            Directory.CreateDirectory(pasta);
            var arquivo = Path.Combine(pasta, Pacote);
            using (var r = await Pedir(nova.Endereco, "application/octet-stream", origem, new CancellationTokenSource(TimeSpan.FromMinutes(20)).Token) ?? throw new Falha("O arquivo não está mais publicado."))
            await using (var saida = File.Create(arquivo))
                await r.Content.CopyToAsync(saida);
            string resumo;
            await using (var entrada = File.OpenRead(arquivo)) resumo = Convert.ToHexStringLower(await SHA256.HashDataAsync(entrada));
            if (resumo != nova.Resumo) { File.Delete(arquivo); throw new Falha("O arquivo chegou diferente do publicado."); }
            var info = FileVersionInfo.GetVersionInfo(arquivo);
            if (info.ProductName?.Trim() != "Central Muse" || info.ProductVersion?.Trim() != nova.Versao) { File.Delete(arquivo); throw new Falha("O pacote não é a versão anunciada do Central Muse."); }
            Concluir(arquivo);
        }
        catch (Exception e) when (e is not OutOfMemoryException)
        {
            Aviso = "Não atualizei. " + (e is Falha ? e.Message : e is HttpRequestException or TaskCanceledException ? "O download parou no meio. Tente de novo." : e.Message);
        }
        Ocupado = false;
        Mudou?.Invoke();
    }

    /// O instalador espera este app sair, troca os arquivos e reabre. Uma cópia solta não tem o que trocar.
    public static void Instalar(string instalador)
    {
        if (!Vigia.Instalado) throw new Falha("Esta cópia não foi instalada. Baixe o instalador na página do projeto.");
        Process.Start(new ProcessStartInfo(instalador, "/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /REABRIR=1") { UseShellExecute = false })?.Dispose();
    }

    /// `null` é "não há versão nova". 404 é "nada publicado".
    public static async Task<Nova?> Buscar(string origem, string atual)
    {
        using var r = await Pedir($"{origem}/releases/latest", "application/vnd.github+json", origem, new CancellationTokenSource(TimeSpan.FromSeconds(60)).Token);
        return r == null ? null : Ler(await r.Content.ReadAsStringAsync(), atual);
    }

    public static Nova? Ler(string json, string atual)
    {
        using var d = JsonDocument.Parse(json);
        var r = d.RootElement;
        if (r.GetProperty("draft").GetBoolean() || r.GetProperty("prerelease").GetBoolean()) return null;
        var tag = r.GetProperty("tag_name").GetString() ?? "";
        if (!FormaDaTag().IsMatch(tag) || !Version.TryParse(tag[1..], out var nova) || nova <= Version.Parse(atual)) return null;
        foreach (var a in r.GetProperty("assets").EnumerateArray())
        {
            // Uma versão só de Mac e Android não tem este arquivo: aí não há novidade para o Windows.
            if (a.GetProperty("name").GetString() != Pacote) continue;
            var resumo = a.TryGetProperty("digest", out var x) ? x.GetString() ?? "" : "";
            return FormaDoResumo().IsMatch(resumo) ? new(tag[1..], a.GetProperty("url").GetString()!, resumo[7..]) : null;
        }
        return null;
    }

    [GeneratedRegex(@"^v\d+(\.\d+){1,2}$")] private static partial Regex FormaDaTag();
    [GeneratedRegex("^sha256:[0-9a-f]{64}$")] private static partial Regex FormaDoResumo();

    private static readonly HttpClient rede = new() { Timeout = Timeout.InfiniteTimeSpan, DefaultRequestHeaders = { { "User-Agent", "CentralMuse" } } };

    /// Leitura anônima, só de endereços debaixo da origem.
    private static async Task<HttpResponseMessage?> Pedir(string endereco, string tipo, string origem, CancellationToken limite)
    {
        if (!endereco.StartsWith(origem + "/", StringComparison.Ordinal)) throw new Falha("Endereço inesperado.");
        using var p = new HttpRequestMessage(HttpMethod.Get, endereco) { Headers = { { "Accept", tipo } } };
        var r = await rede.SendAsync(p, HttpCompletionOption.ResponseHeadersRead, limite);
        if (r.StatusCode == HttpStatusCode.OK) return r;
        r.Dispose();
        return r.StatusCode switch
        {
            HttpStatusCode.NotFound => null,
            HttpStatusCode.Forbidden or HttpStatusCode.TooManyRequests => throw new Falha("O GitHub pediu para esperar. Tente daqui a uma hora."),
            var c => throw new Falha($"O GitHub respondeu {(int)c}."),
        };
    }

    public sealed class Falha(string texto) : Exception(texto);
}
