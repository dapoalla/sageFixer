SAGE NETWORK CHECK - setup notes for IT
=======================================

WHAT IT IS
  A one-click check for the accounting PCs. It tests the network, firewall,
  Windows services, the server (name, ping, port 445), the shared folder
  (open, write, speed, response time), mapped drives, Sage (installed, data
  folder, database ports) and internet.

  The user sees a very simple page: a big green / amber / red result, one plain
  sentence, a few "things you can try", and a big "Save report" button.
  All the technical detail goes into a PDF report for IT.

  No admin rights needed. Nothing is changed on the PC (apart from one small
  test file on the share, which is created and deleted again).

FILES
  Run-SageNetCheck.bat         - double-click to run the check
  Install-DesktopShortcut.bat  - run once per user: puts "Sage Network Check" on the desktop
  SageNetCheck.ps1             - the checks (PowerShell 5.1, built into Windows 10/11)
  report-template.html         - the page and PDF design
  config.psd1                  - YOUR SETTINGS (edit this)
  Reports\                     - every result is kept here too (page + PDF, last 20)

SET-UP (once)
  1. Open config.psd1 in Notepad and set:
       - SupportName (shown to users, default "IT Support"), SupportEmail,
         SupportWhatsApp (international format, e.g. 2348012345678)
       - ServerName and ServerIP
       - Shares and ExpectedDrives (the UNC path(s) Sage uses, and the drive letter)
       - SageDataPath, and optionally SageMarkerFile (a company data file to test-read)
       - SagePorts: remove the # in front of the line(s) for your Sage version:
           Sage 300 / 200 / Evolution (SQL Server) ...... 1433
           Sage 50 US/Canada (Actian/Pervasive) ......... 1583 and 3351
         No comma after the last line that is switched on.
       - Optional: ReportUploadPath = a shared folder (e.g. \\SAGESERVER\ITReports, everyone
         needs write access). Every PDF is also copied there automatically.
  2. Copy the whole SageNetCheck folder to each PC, e.g. C:\SageNetCheck
     (a local folder, not a network share - the check must work when the server is down).
  3. On each PC, signed in as the user, double-click Install-DesktopShortcut.bat.

WHAT THE USER DOES
  1. Double-click "Sage Network Check" on the desktop.
     A small "Sign in to the Sage server" window pops up with the user name already
     filled in. They type the server password and click Connect.
     The tool then closes the old connection to the server (never while files are
     open - Sage must be closed), signs in again, re-maps the Sage drive and, if
     "Remember on this computer" is ticked, saves the login in Windows Credential
     Manager so it reconnects by itself after a restart. Wrong password = they get
     3 tries; "Skip" runs the test on the existing connection.
     Then it runs the checks (about a minute).
  2. The result opens in Microsoft Edge. They click "Save report", type a name,
     choose a folder (e.g. Desktop) and click Save.
  3. They click WhatsApp or Email (a short message is already written) and attach
     the saved PDF.

FOR IT
  - To see every check in the console window:
      powershell -ExecutionPolicy Bypass -File C:\SageNetCheck\SageNetCheck.ps1 -Detailed
  - The PDF is made with Microsoft Edge (built into Windows 10/11; Chrome also works).
    If neither is found, the Save button opens the Print window - choose "Save as PDF".
  - Run it as the normal user, NOT "Run as administrator" - admin sessions cannot see
    the user's mapped drives.
  - If Windows SmartScreen warns about the .bat on first run, click
    "More info > Run anyway", or right-click the files > Properties > Unblock.
  - The password is only used for the sign-in. It is never shown, written to the
    report/PDF or saved anywhere except Windows Credential Manager (if Remember is
    ticked, and only for that Windows user).
  - The sign-in result is the first line of the "Shared folders" section in the PDF
    (e.g. wrong password, account locked, error 1219, open files).
  - To change settings later, edit config.psd1 and copy it to the PCs again.
