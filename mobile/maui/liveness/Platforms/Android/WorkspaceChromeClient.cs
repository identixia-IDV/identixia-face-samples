using Android.Webkit;

namespace Identixia.Workspace;

/// Grants the workspace the camera once the app holds the permission, and answers photo pickers with the system picker.
public sealed class WorkspaceChromeClient : WebChromeClient
{
    public override void OnPermissionRequest(PermissionRequest? request)
    {
        if (request is null) return;
        MainThread.BeginInvokeOnMainThread(async () =>
        {
            var status = await Permissions.RequestAsync<Permissions.Camera>();
            if (status == PermissionStatus.Granted) request.Grant(request.GetResources());
            else request.Deny();
        });
    }

    public override bool OnShowFileChooser(Android.Webkit.WebView? view, IValueCallback? callback, FileChooserParams? parameters)
    {
        if (callback is null) return false;
        MainThread.BeginInvokeOnMainThread(async () =>
        {
            try
            {
                var picked = await FilePicker.Default.PickAsync(new PickOptions { FileTypes = FilePickerFileType.Images });
                callback.OnReceiveValue(picked is null ? null : new[] { Android.Net.Uri.FromFile(new Java.IO.File(picked.FullPath))! });
            }
            catch
            {
                callback.OnReceiveValue(null);
            }
        });
        return true;
    }
}
