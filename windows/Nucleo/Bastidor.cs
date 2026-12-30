using Microsoft.Web.WebView2.WinForms;

namespace CentralMuse;

/// Onde a página fica quando nenhuma tela a mostra. O Muse só desenha o que está "visível",
/// então esta janela existe fora de todos os monitores, sem botão na barra de tarefas nem no Alt+Tab.
public sealed class Bastidor : Form
{
    public Bastidor()
    {
        FormBorderStyle = FormBorderStyle.None;
        ShowInTaskbar = false;
        StartPosition = FormStartPosition.Manual;
        Bounds = Fora;
        Text = "Central Muse (bastidor)";
    }

    private static Rectangle Fora => new(SystemInformation.VirtualScreen.Left - 3000, SystemInformation.VirtualScreen.Top - 3000, 1280, 860);

    protected override bool ShowWithoutActivation => true;

    protected override CreateParams CreateParams
    {
        get
        {
            const int semAtivar = 0x08000000, ferramenta = 0x00000080;
            var p = base.CreateParams;
            p.ExStyle |= semAtivar | ferramenta;
            return p;
        }
    }

    // Alt+F4 ou o sistema não fecham o bastidor antes do app.
    protected override void OnFormClosing(FormClosingEventArgs e)
    {
        if (e.CloseReason == CloseReason.UserClosing) e.Cancel = true;
        base.OnFormClosing(e);
    }

    public void Guardar(WebView2 pagina)
    {
        // Trocar de monitor pode deixar o canto antigo dentro da tela.
        if (Bounds != Fora) Bounds = Fora;
        if (!Visible) Show();
        if (pagina.Parent == this) return;
        pagina.Parent = this;
        pagina.Bounds = ClientRectangle;
    }
}
