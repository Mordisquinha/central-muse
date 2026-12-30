using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.WinForms;

namespace CentralMuse;

/// Um motor de navegador (WebView2) para o app todo, com um perfil isolado por conta.
public sealed class Navegador
{
    public const string PerfilDaCasca = "casca";
    private readonly CoreWebView2Environment ambiente;

    private Navegador(CoreWebView2Environment ambiente) => this.ambiente = ambiente;

    public static async Task<Navegador> Abrir(string pasta)
    {
        // O Muse só desenha o que está "visível". Sem isto, uma janela coberta congelaria os agentes.
        var opcoes = new CoreWebView2EnvironmentOptions
        {
            AdditionalBrowserArguments = "--disable-features=CalculateNativeWinOcclusion --disable-backgrounding-occluded-windows --disable-renderer-backgrounding --disable-background-timer-throttling",
            Language = "pt-BR",
        };
        return new Navegador(await CoreWebView2Environment.CreateAsync(null, pasta, opcoes));
    }

    public async Task Preparar(WebView2 vista, string perfil)
    {
        var o = ambiente.CreateCoreWebView2ControllerOptions();
        o.ProfileName = perfil;
        await vista.EnsureCoreWebView2Async(ambiente, o);
        var c = vista.CoreWebView2;
        // Sempre claro, mesmo com o Windows no escuro.
        c.Profile.PreferredColorScheme = CoreWebView2PreferredColorScheme.Light;
        // Quem guarda senha é a pessoa, não este app.
        c.Profile.IsPasswordAutosaveEnabled = false;
        c.Profile.IsGeneralAutofillEnabled = false;
        c.Settings.IsPasswordAutosaveEnabled = false;
        c.Settings.IsGeneralAutofillEnabled = false;
        c.Settings.IsStatusBarEnabled = false;
        c.Settings.AreDevToolsEnabled = false;
        c.Settings.AreHostObjectsAllowed = false;
    }
}
