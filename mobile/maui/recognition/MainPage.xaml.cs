namespace Identixia.Workspace;

/// The Identixia workspace in a full-screen web view. It draws the home screen, feature pages, and tab bar,
/// and runs on the SDK through IdentixiaBridge.
public partial class MainPage : ContentPage
{
    public MainPage()
    {
        InitializeComponent();
        Workspace.SetInvokeJavaScriptTarget(new WorkspaceTarget());
    }

    /// Methods the workspace calls through window.HybridWebView.InvokeDotNet.
    public sealed class WorkspaceTarget
    {
        private readonly IdentixiaBridge bridge = new();

        public Task<string> Bridge(string method, string args) => bridge.Call(method, args);
    }

    /// Android back returns from a feature page to the home screen, then leaves the app.
    protected override bool OnBackButtonPressed()
    {
        _ = GoBack();
        return true;
    }

    private async Task GoBack()
    {
        var went = await Workspace.EvaluateJavaScriptAsync("history.state && history.state.view ? (history.back(), 'yes') : 'no'");
        if (went != "yes")
        {
#if ANDROID
            Platform.CurrentActivity?.MoveTaskToBack(true);
#endif
        }
    }
}
