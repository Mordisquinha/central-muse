using System.Text.Json;
using System.Text.Json.Serialization;

namespace CentralMuse;

/// Uma conta do Muse. Guarda só apelido e cor: o login fica no perfil de navegador da conta.
public sealed class Conta
{
    /// Até o Muse dizer o nome do agente.
    public const string SemNome = "Novo agente";

    [JsonPropertyName("id")] public Guid Id { get; init; } = Guid.NewGuid();
    [JsonPropertyName("nome")] public string Nome { get; set; } = SemNome;
    [JsonPropertyName("cor")] public string Cor { get; set; } = "azul";
    [JsonPropertyName("pausada")] public bool Pausada { get; set; }

    [JsonIgnore]
    public string Iniciais
    {
        get
        {
            var partes = Nome.Split(' ', StringSplitOptions.RemoveEmptyEntries).Take(2)
                .Select(p => System.Globalization.StringInfo.GetNextTextElement(p)).ToArray();
            return partes.Length == 0 ? "?" : string.Concat(partes).ToUpperInvariant();
        }
    }
}

/// Cor de um agente: um nome da paleta ou qualquer cor livre em "#RRGGBB". Os nomes são os mesmos do Mac e do Android.
public static class Cores
{
    public static readonly (string Nome, string Rotulo, string Hex)[] Tabela =
    [
        ("azul", "Azul", "#007AFF"), ("verde", "Verde", "#34C759"), ("laranja", "Laranja", "#FF9500"), ("rosa", "Rosa", "#FF2D55"),
        ("ciano", "Ciano", "#32ADE6"), ("amarelo", "Amarelo", "#FFCC00"), ("vermelho", "Vermelho", "#FF3B30"), ("grafite", "Grafite", "#8E8E93"),
        ("roxo", "Roxo", "#AF52DE"), ("indigo", "Índigo", "#5856D6"), ("menta", "Menta", "#00C7BE"), ("petroleo", "Petróleo", "#30B0C7"),
        ("marrom", "Marrom", "#A2845E"), ("coral", "Coral", "#FF6F61"), ("lima", "Lima", "#9BC53D"), ("oliva", "Oliva", "#7A8B3A"),
        ("vinho", "Vinho", "#8E2344"), ("magenta", "Magenta", "#D81B9A"), ("lavanda", "Lavanda", "#9D8DF1"), ("ceu", "Céu", "#6CB8F0"),
        ("marinho", "Marinho", "#24477F"), ("floresta", "Floresta", "#1F6B45"), ("dourado", "Dourado", "#C2922E"), ("areia", "Areia", "#BFA27A"),
    ];

    public static bool Livre(string cor) => cor.Length == 7 && cor[0] == '#' && cor.Skip(1).All(char.IsAsciiHexDigit);
    public static bool Valida(string cor) => Livre(cor) || Tabela.Any(c => c.Nome == cor);
    public static string Hex(string cor) => Livre(cor) ? cor : Tabela.FirstOrDefault(c => c.Nome == cor).Hex ?? "#8E8E93";
}

public enum Situacao { Carregando, Entrar, Pronto, Inativo, Trabalhando, Desconhecida, ForaDoMuse, Pausada, Falha }

public static class Situacoes
{
    public static string Texto(this Situacao s) => s switch
    {
        Situacao.Carregando => "Abrindo",
        Situacao.Entrar => "Precisa entrar",
        Situacao.Pronto => "Pronto",
        Situacao.Inativo => "Inativo",
        Situacao.Trabalhando => "Trabalhando",
        Situacao.Desconhecida => "Conversa não reconhecida",
        Situacao.ForaDoMuse => "Em página de login ou externa",
        Situacao.Pausada => "Pausado",
        _ => "Sem conexão",
    };

    public static string Ponto(this Situacao s) => s switch
    {
        Situacao.Pronto => "verde",
        Situacao.Trabalhando => "azul",
        Situacao.Entrar or Situacao.ForaDoMuse or Situacao.Desconhecida => "laranja",
        Situacao.Falha => "vermelho",
        _ => "cinza",
    };

    /// A conversa está aberta e foi reconhecida.
    public static bool Lida(this Situacao s) => s is Situacao.Pronto or Situacao.Inativo or Situacao.Trabalhando;
}

public sealed record Opcao(
    [property: JsonPropertyName("rotulo")] string Rotulo,
    [property: JsonPropertyName("tipo")] string Tipo,
    [property: JsonPropertyName("sempre")] bool Sempre,
    [property: JsonPropertyName("ligado")] bool Ligado);

public sealed record Pedido(
    [property: JsonPropertyName("id")] string Id,
    [property: JsonPropertyName("titulo")] string Titulo,
    [property: JsonPropertyName("texto")] string Texto,
    [property: JsonPropertyName("cortado")] bool Cortado,
    [property: JsonPropertyName("ambiguo")] bool Ambiguo,
    [property: JsonPropertyName("opcoes")] Opcao[] Opcoes)
{
    public bool IgualA(Pedido o) => (Id, Titulo, Texto, Cortado, Ambiguo) == (o.Id, o.Titulo, o.Texto, o.Cortado, o.Ambiguo) && Opcoes.SequenceEqual(o.Opcoes);
}

/// O que a ponte devolve em `estado()`.
sealed record Leitura(
    [property: JsonPropertyName("situacao")] string Situacao,
    [property: JsonPropertyName("rascunho")] bool Rascunho,
    [property: JsonPropertyName("pedidos")] Pedido[] Pedidos,
    [property: JsonPropertyName("avatar")] string? Avatar,
    [property: JsonPropertyName("nome")] string? Nome,
    [property: JsonPropertyName("atividade")] string? Atividade,
    [property: JsonPropertyName("pulso")] string? Pulso);

public enum Resultado { Enviando, Enviado, Preenchido, Incerto, NaoEnviado }

public sealed record Entrega(Resultado Tipo, string Texto)
{
    public static readonly Entrega Enviando = new(Resultado.Enviando, "Enviando");
    public static readonly Entrega Enviado = new(Resultado.Enviado, "Enviado");
    public static readonly Entrega Preenchido = new(Resultado.Preenchido, "Texto no campo, falta enviar");
    public static Entrega Incerto(string motivo) => new(Resultado.Incerto, motivo);
    public static Entrega NaoEnviado(string motivo) => new(Resultado.NaoEnviado, motivo);
}

/// Onde a ponte pode agir. Fora daqui (login, sites externos) ela nem é carregada.
public sealed record Endereco(string Inicio, params string[] Hospedes)
{
    public static readonly Endereco Muse = new("https://muse.ai/", "muse.ai", "www.muse.ai", "agent.meta.ai");

    public bool PermitePonte(string? url) =>
        Uri.TryCreate(url, UriKind.Absolute, out var u) && u.Scheme == new Uri(Inicio).Scheme && Hospedes.Contains(u.Host.ToLowerInvariant());
}

public static class Pastas
{
    public static readonly string Dados = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Central Muse");

    /// Grava ao lado e troca: uma queda no meio não deixa arquivo pela metade.
    public static void Gravar(string arquivo, string texto)
    {
        Directory.CreateDirectory(Path.GetDirectoryName(arquivo)!);
        var novo = arquivo + ".novo";
        File.WriteAllText(novo, texto);
        File.Move(novo, arquivo, overwrite: true);
    }
}

/// Lista de contas em disco. Sem segredos dentro.
public sealed class LivroDeContas(string arquivo)
{
    public List<Conta> Ler() => File.Exists(arquivo) ? JsonSerializer.Deserialize<List<Conta>>(File.ReadAllText(arquivo)) ?? throw new JsonException() : [];
    public void Gravar(List<Conta> contas) => Pastas.Gravar(arquivo, JsonSerializer.Serialize(contas));
}

public sealed class Ajustes
{
    [JsonPropertyName("leitura")] public bool Leitura { get; set; } = true;
    [JsonPropertyName("avisos")] public bool Avisos { get; set; } = true;
    /// O primeiro fechar explica que o app continua na bandeja.
    [JsonPropertyName("sabeDaBandeja")] public bool SabeDaBandeja { get; set; }
    [JsonPropertyName("janela")] public int[]? Janela { get; set; }
    [JsonPropertyName("maximizada")] public bool Maximizada { get; set; }
    /// Última versão avisada em notificação, e a senha de uso único do botão dela.
    [JsonPropertyName("versaoAvisada")] public string? VersaoAvisada { get; set; }
    [JsonPropertyName("senhaDoAviso")] public string? SenhaDoAviso { get; set; }

    [JsonIgnore] public string Arquivo { get; private set; } = "";

    public static Ajustes Ler(string pasta)
    {
        var arquivo = Path.Combine(pasta, "ajustes.json");
        Ajustes a;
        try { a = JsonSerializer.Deserialize<Ajustes>(File.ReadAllText(arquivo)) ?? new(); } catch { a = new(); }
        a.Arquivo = arquivo;
        return a;
    }

    public void Gravar()
    {
        try { Pastas.Gravar(Arquivo, JsonSerializer.Serialize(this)); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { }
    }
}
