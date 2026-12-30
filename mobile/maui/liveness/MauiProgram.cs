using Microsoft.Maui.Handlers;

namespace Identixia.Workspace;

public static class MauiProgram
{
    public static MauiApp CreateMauiApp()
    {
        var builder = MauiApp.CreateBuilder();
        builder.UseMauiApp<App>();
#if ANDROID
        // The workspace asks for the camera and for photos through the web view.
        HybridWebViewHandler.Mapper.AppendToMapping("IdentixiaWorkspace", (handler, _) =>
        {
            handler.PlatformView.Settings.MediaPlaybackRequiresUserGesture = false;
            handler.PlatformView.SetWebChromeClient(new WorkspaceChromeClient());
        });
#endif
#if DEBUG
        builder.Services.AddHybridWebViewDeveloperTools();
#endif
        return builder.Build();
    }
}
