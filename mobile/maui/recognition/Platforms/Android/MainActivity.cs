using Android.App;
using Android.Content.PM;

namespace Identixia.Workspace;

[Activity(Theme = "@style/Maui.SplashTheme", MainLauncher = true, LaunchMode = LaunchMode.SingleTop, ScreenOrientation = ScreenOrientation.Portrait,
    ConfigurationChanges = ConfigChanges.ScreenSize | ConfigChanges.Orientation | ConfigChanges.UiMode | ConfigChanges.ScreenLayout |
                           ConfigChanges.SmallestScreenSize | ConfigChanges.Density)]
public class MainActivity : MauiAppCompatActivity
{
    protected override void OnCreate(Android.OS.Bundle? savedInstanceState)
    {
        base.OnCreate(savedInstanceState);
        if (Window is { } window)
        {
            window.SetStatusBarColor(Android.Graphics.Color.ParseColor("#F3F6FC"));
            window.SetNavigationBarColor(Android.Graphics.Color.ParseColor("#F3F6FC"));
            var bars = AndroidX.Core.View.WindowCompat.GetInsetsController(window, window.DecorView);
            bars.AppearanceLightStatusBars = true;
            bars.AppearanceLightNavigationBars = true;
        }
    }
}
