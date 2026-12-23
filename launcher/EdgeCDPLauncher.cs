using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Text;
using System.Windows.Forms;

[assembly: AssemblyTitle("EdgeCDP")]
[assembly: AssemblyProduct("EdgeCDP")]
[assembly: AssemblyDescription("Microsoft Edge launcher with a dedicated profile and local CDP.")]
[assembly: AssemblyCompany("Local EdgeCDP")]
[assembly: AssemblyVersion("1.0.0.0")]
[assembly: AssemblyFileVersion("1.0.0.0")]

public static class EdgeCDPLauncher
{
    [STAThread]
    public static int Main(string[] args)
    {
        try
        {
            Process.Start(PrepareLaunch(args));
            return 0;
        }
        catch (ArgumentException)
        {
            MessageBox.Show("EdgeCDP accepts one HTTP or HTTPS link.", "EdgeCDP",
                MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 2;
        }
        catch (Exception)
        {
            // Deliberately omit URLs, arguments and exception details from diagnostics.
            MessageBox.Show("EdgeCDP could not start Microsoft Edge. Check that Edge is installed.",
                "EdgeCDP", MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 1;
        }
    }

    // This method builds the plan without starting a process, so it can be tested offline.
    public static ProcessStartInfo PrepareLaunch(string[] args)
    {
        string target = ValidateTarget(args);
        string profile = Path.Combine(Environment.GetFolderPath(
            Environment.SpecialFolder.LocalApplicationData), "EdgeAIProfile");
        string[] launchArgs = new string[] {
            "--user-data-dir=" + profile,
            "--remote-debugging-address=127.0.0.1",
            "--remote-debugging-port=9222",
            "--no-first-run",
            "--no-default-browser-check",
            "--disable-features=msEdgeFirstRunExperience",
            "--",
            target
        };
        StringBuilder commandLine = new StringBuilder();
        for (int i = 0; i < launchArgs.Length; i++)
        {
            if (i > 0) commandLine.Append(' ');
            commandLine.Append(QuoteWindowsArgument(launchArgs[i]));
        }
        return new ProcessStartInfo {
            FileName = FindInstalledEdge(),
            Arguments = commandLine.ToString(),
            UseShellExecute = false,
            WorkingDirectory = Environment.GetFolderPath(
                Environment.SpecialFolder.LocalApplicationData)
        };
    }

    public static string ValidateTarget(string[] args)
    {
        if (args == null || args.Length == 0) return "about:blank";
        if (args.Length != 1 || String.IsNullOrWhiteSpace(args[0]))
            throw new ArgumentException("Expected one HTTP or HTTPS URL.");
        string target = args[0];
        foreach (char c in target)
            if (Char.IsControl(c)) throw new ArgumentException("Control characters are not accepted.");
        Uri parsed;
        if (!Uri.TryCreate(target, UriKind.Absolute, out parsed) ||
            (parsed.Scheme != Uri.UriSchemeHttp && parsed.Scheme != Uri.UriSchemeHttps) ||
            String.IsNullOrEmpty(parsed.Host))
            throw new ArgumentException("Only HTTP and HTTPS URLs are accepted.");
        // Preserve the original URL exactly, including escaping and query ordering.
        return target;
    }

    public static string QuoteWindowsArgument(string value)
    {
        if (value == null) throw new ArgumentNullException("value");
        StringBuilder quoted = new StringBuilder();
        quoted.Append('"');
        int backslashes = 0;
        foreach (char c in value)
        {
            if (c == '\\') { backslashes++; continue; }
            if (c == '"')
            {
                quoted.Append('\\', backslashes * 2 + 1);
                quoted.Append('"');
            }
            else
            {
                quoted.Append('\\', backslashes);
                quoted.Append(c);
            }
            backslashes = 0;
        }
        quoted.Append('\\', backslashes * 2);
        quoted.Append('"');
        return quoted.ToString();
    }

    private static string FindInstalledEdge()
    {
        string suffix = Path.Combine("Microsoft", "Edge", "Application", "msedge.exe");
        string[] roots = new string[] {
            Environment.GetFolderPath(Environment.SpecialFolder.ProgramFilesX86),
            Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles),
            Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData)
        };
        foreach (string root in roots)
        {
            if (String.IsNullOrEmpty(root)) continue;
            string candidate = Path.Combine(root, suffix);
            if (File.Exists(candidate)) return candidate;
        }
        throw new FileNotFoundException("Microsoft Edge is not installed.");
    }
}
