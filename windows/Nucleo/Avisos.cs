using System.Runtime.InteropServices;
using System.Security;
using System.Security.Cryptography;
using Microsoft.Win32;
using Windows.Data.Xml.Dom;
using Windows.UI.Notifications;

namespace CentralMuse;

/// Notificações do Windows. O clique volta por um endereço próprio, `centralmuse:`, que o instalador registra.
public static class Avisos
{
    public const string Identidade = "CentralMuse.App", Esquema = "centralmuse:";

    /// O Windows só mostra notificação de quem tem nome e ícone registrados.
    public static void Registrar()
    {
        SetCurrentProcessExplicitAppUserModelID(Identidade);
        using var k = Registry.CurrentUser.CreateSubKey($@"Software\Classes\AppUserModelId\{Identidade}");
        k.SetValue("DisplayName", "Central Muse");
        k.SetValue("IconUri", Path.Combine(AppContext.BaseDirectory, "casca", "icone.png"));
    }

    /// Avisa uma vez por versão. Devolve falso se já avisou ou se o Windows não deixa.
    public static bool Versao(string versao, Ajustes ajustes)
    {
        if (ajustes.VersaoAvisada == versao) return false;
        // Qualquer site pode chamar `centralmuse:`. Sem a senha deste aviso, a chamada só abre o app.
        var senha = Convert.ToHexStringLower(RandomNumberGenerator.GetBytes(16));
        ajustes.SenhaDoAviso = senha;
        ajustes.Gravar();
        if (!Mostrar("versao", $"Central Muse {versao} disponível", "Clique em Atualizar. O app reabre sozinho e os logins continuam.", $"atualizar?{senha}", "Atualizar")) return false;
        ajustes.VersaoAvisada = versao;
        ajustes.Gravar();
        return true;
    }

    public static bool Pedido(Pendencia p) => Mostrar(p.Id, $"{p.Conta.Nome} pede sua aprovação", p.Pedido.Titulo, "aprovacoes");

    private static bool Mostrar(string etiqueta, string titulo, string texto, string destino, string? botao = null)
    {
        static string E(string s) => SecurityElement.Escape(new string([.. s.Where(c => !char.IsControl(c))])) ?? "";
        var acoes = botao == null ? "" : $"""<actions><action content="{botao}" activationType="protocol" arguments="{Esquema}{destino}"/></actions>""";
        try
        {
            var x = new XmlDocument();
            x.LoadXml($"""<toast activationType="protocol" launch="{Esquema}{destino}"><visual><binding template="ToastGeneric"><text>{E(titulo)}</text><text>{E(texto)}</text></binding></visual>{acoes}</toast>""");
            var quem = ToastNotificationManager.CreateToastNotifier(Identidade);
            if (quem.Setting != NotificationSetting.Enabled) return false;
            quem.Show(new ToastNotification(x) { Tag = Convert.ToHexStringLower(SHA256.HashData(System.Text.Encoding.UTF8.GetBytes(etiqueta)))[..16] });
            return true;
        }
        // Windows sem serviço de notificações (algumas edições corporativas).
        catch (Exception e) when (e is COMException or UnauthorizedAccessException or InvalidOperationException) { return false; }
    }

    [DllImport("shell32.dll")] private static extern int SetCurrentProcessExplicitAppUserModelID([MarshalAs(UnmanagedType.LPWStr)] string id);
}
