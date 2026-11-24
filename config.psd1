@{
    # =====================================================================
    #  SAGE NETWORK CHECK - SETTINGS
    #  Edit this file ONCE, then copy the whole folder to every accounting PC.
    #  Text values go inside 'single quotes'. Use $true / $false for yes/no.
    # =====================================================================

    # ---- Who the results are sent to -----------------------------------
    CompanyName      = 'Accounts Department'
    SupportName      = 'IT Support'       # shown to users as who to send the report to
    SupportEmail     = ''                   # '' = user picks who to email
    SupportWhatsApp  = ''                   # '' = user picks the WhatsApp contact

    # ---- The Sage / file server ----------------------------------------
    ServerName       = 'Server1'         # Windows computer name of the server
    ServerIP         = ''       # left blank on purpose - the server is found by name

    # Shared folders every PC must be able to open (UNC paths)
    Shares           = @(
        '\\server1\Peachtree\Company'
    )

    # Drive letters that must be mapped on every PC.  Use @{} if you don't map drives.
    ExpectedDrives   = @{
        'z:' = '\\server1\Peachtree\Company'
    }

    # ---- Sign-in pop-up (re-connects to the server before testing) --------
    LoginPrompt      = 'Always'     # 'Always'   = ask for the server password every time
                                    # 'IfNeeded' = only ask when the Sage folder will not open
                                    # 'Never'    = no pop-up
    ServerUser       = 'Server1\accounts'     # user name filled in for them (they can change it).
                                    # A plain name like 'accounts' is turned into 'Server1\accounts'.
    RememberLogin    = $true        # tick "Remember on this computer" by default (saved in Windows
                                    # Credential Manager so the drive reconnects after a restart)

    WriteTest        = $true    # create + delete a small test file to prove write permission and measure speed
    SpeedTestMB      = 5        # size of the speed-test file in MB (0 = skip speed test)
    UsesGuestAccess  = $false   # $true if the share is on a NAS that uses guest access (no username/password)

    # ---- Sage ------------------------------------------------------------
    SageProductName  = 'Sage'
    SageDataPath     = '\\server1\Peachtree\Company'   # folder holding the company data
    SageMarkerFile   = ''        # optional: a file inside SageDataPath that must be readable,
                                 # e.g. 'COMPANY.001\COMPANY.DAT'  ('' = skip)
    # Sage saves a settings file on every PC that says where the company data is (DATAPATH).
    # The check reads it and makes sure it points to SageExpectedDataPath.
    SageIniFolder        = '%ProgramData%\Sage\Peachtree'   # where that settings file lives
    SageIniPattern       = 'peachtree*'                      # file name, e.g. peachtree330.ini
    SageExpectedDataPath = '\\server1\Peachtree\Company'     # where DATAPATH SHOULD point


    # Where Sage is installed on the PCs (first one found is used; '' entries ignored)
    SageExePaths     = @(
        'C:\Program Files (x86)\Sage\Peachtree\Peachw.exe',
        'C:\Program Files (x86)\Sage\Accounts\Sage.exe',
        'C:\Program Files (x86)\Sage Evolution\Evolution.exe'
    )
    SageProcessNames = @('Peachw', 'Sage', 'Sage50Accounts', 'Evolution', 'a4wdesk')
    SageAppPattern   = 'Sage|Pastel|Peachtree|Actian|Pervasive'   # used to list installed Sage software

    # Network ports the Sage DATABASE uses on the server - the "handshake" test.
    # Remove the # in front of the line(s) that match your Sage version.
    # Separate entries with a comma; no comma after the last one.
    SagePorts        = @(
        # @{ Port = 1433; Name = 'Microsoft SQL Server (Sage 300 / Sage 200 / Evolution)' },
        # @{ Port = 1583; Name = 'Actian/Pervasive PSQL (Sage 50 US/Canada)' },
        # @{ Port = 3351; Name = 'Actian/Pervasive PSQL relational' }
    )

    # Windows services that must be running on the PCs for Sage (e.g. 'psqlWGE' for Pervasive Workgroup)
    SageLocalServices = @()

    # Any other Windows services that must be running, e.g. @('Spooler')
    ExtraServices    = @()

    # ---- Internet & reports ----------------------------------------------
    InternetRequired = $false    # $true if Sage needs internet (cloud licensing, Sage Drive etc.)
    InternetTestHost = 'www.google.com'

    # Optional: a shared folder where every report is also copied automatically, so you
    # can look at it without the user sending anything, e.g. '\\server1\ITReports'
    ReportUploadPath = ''
    KeepReports      = 20        # how many old reports to keep on each PC
}
