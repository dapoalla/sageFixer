# 🩺 Sage Network Check

**A one-click "doctor's visit" for the accounting PCs.**

When Sage says *"cannot find the company data"*, freezes, or just won't open, this little tool checks everything between the PC and the Sage server. That covers the cable, Wi-Fi, firewall, server, shared folder and Sage's own settings. Then it gives a simple answer:

| | What it means |
|---|---|
| 🟢 **All good** | The PC is connected properly. |
| 🟡 **Needs attention** | Sage should work, but something could be better. |
| 🔴 **Problem found** | Something is broken. The page says what to try. |

It also creates a **PDF report** that can be sent to IT on WhatsApp or by email. No more "it's not working" phone calls with no details. 🎉

> ✅ No admin password needed &nbsp;•&nbsp; ✅ Doesn't change anything on the PC &nbsp;•&nbsp; ✅ Takes about 1 minute

---

## 📦 What's in the box

| File | What it does |
|---|---|
| `Run-SageNetCheck.bat` | ▶️ Runs the check |
| `Install-DesktopShortcut.bat` | 🖱️ Puts a "Sage Network Check" icon on the desktop |
| `config.psd1` | ⚙️ Your settings (server name, Sage folder) |
| `SageNetCheck.ps1` | 🧠 The brain. Please don't touch |
| `report-template.html` | 🎨 How the result page and PDF look |
| `README.txt` | 📝 Extra notes for IT |

---

## 🧭 Setting it up: step by step

You only do this **once per PC**. Grab a cup of tea ☕, it takes about 5 minutes.

### Step 1: Download the files 📥

1. Near the top of this GitHub page, click the green **`<> Code`** button.
2. Click **Download ZIP**.
3. The file `SageNetCheck-main.zip` goes into your **Downloads** folder.

> 💡 Copying to several PCs? Put the ZIP on a USB stick, or in a shared folder, and use it on each PC.

### Step 2: "Unblock" the ZIP 🔓 (important!)

Windows is suspicious of files from the internet. If you skip this step, Windows may refuse to run the tool.

1. Open your **Downloads** folder.
2. **Right-click** `SageNetCheck-main.zip` and choose **Properties**.
3. At the bottom of the **General** tab, tick ☑️ **Unblock**.
   *(If there's no Unblock box, that's fine. Windows is already happy.)*
4. Click **OK**.

### Step 3: Unzip it to the C: drive 📂

1. **Right-click** the ZIP and choose **Extract All…**
2. In the box that says where to extract, type: `C:\`
3. Click **Extract**.
4. Open **This PC → Local Disk (C:)**. You'll see a folder called **`SageNetCheck-main`**.
5. **Right-click** it, choose **Rename**, and call it **`SageNetCheck`**.

✅ You should now have **`C:\SageNetCheck`** with the files from the table above inside.

> ⚠️ Keep it on the PC itself (C:), **not** on the server or a network drive. The tool has to work even when the server is down, because that's exactly when you need it!

### Step 4: Check the settings ⚙️

*(IT usually does this once, then copies the same folder to every PC.)*

1. Open `C:\SageNetCheck`.
2. **Right-click** `config.psd1` and choose **Open with → Notepad**.
3. Check these lines match your office:

   ```
   ServerName           = 'Server1'
   ServerUser           = 'Server1\accounts'
   SageDataPath         = '\\server1\Peachtree\Company'
   SageExpectedDataPath = '\\server1\Peachtree\Company'
   ```

   Also check the folder under `Shares` and the drive letter under `ExpectedDrives` (for example `'z:' = '\\server1\Peachtree\Company'`).

4. Click **File → Save** and close Notepad.

> 💡 Only change the text **inside the 'quotes'**. Leave everything else as it is.

### Step 5: Put the icon on the desktop 🖱️

Do this **logged in as the person who uses this PC**, not as an admin account.

1. In `C:\SageNetCheck`, **double-click** `Install-DesktopShortcut.bat`.
2. A black window appears and says **Shortcut "Sage Network Check" created on the desktop.**
3. Press any key to close it.
4. Look at the desktop. There's a new **Sage Network Check** icon! 🎉

> 🛡️ If a blue **"Windows protected your PC"** box pops up, click **More info → Run anyway**. It only asks once.

### Step 6: Hide the folder 🙈 (optional, but tidy)

This stops curious fingers from deleting or moving files by accident. The desktop icon keeps working.

1. Go to **This PC → Local Disk (C:)**.
2. **Right-click** the `SageNetCheck` folder and choose **Properties**.
3. Tick ☑️ **Hidden**, then click **OK**.
4. If Windows asks, choose **Apply changes to this folder, subfolders and files** and click **OK**.

The folder disappears from view. 🪄

**Need it back later?** In File Explorer, click **View → Show → Hidden items** (Windows 11) or tick **Hidden items** on the **View** tab (Windows 10). Faded folders are the hidden ones.

### Step 7: Try it! 🚀

Double-click **Sage Network Check** on the desktop and follow the next section. If you see a result page, you're done with this PC. ✅

Moving on to the next PC? Repeat **Steps 2–7**, or just copy the whole `C:\SageNetCheck` folder from a PC that's already set up and start at **Step 5**.

---

## 🙋 For the user: when Sage acts up

1. **Close Sage** first. ❌
2. **Double-click** 🩺 **Sage Network Check** on the desktop.
3. A small **"Sign in to the Sage server"** box pops up. The user name is already filled in. Type the **server password** and click **Connect**.
   *(Not sure of the password? Click **Skip**, and the check still runs.)*
4. **Wait about 1 minute.** ⏳ Don't close the black window.
5. Your result opens by itself in Microsoft Edge: 🟢, 🟡 or 🔴, plus a few simple things to try.
6. To send it to IT:
   - Click **💾 Save report**, pick the **Desktop**, and click **Save**.
   - Click **WhatsApp** or **Email**. A short message is already written for you.
   - Choose who to send it to, **attach the saved PDF**, and send. 📤

That's it! You've just saved IT about 20 minutes of guessing. 🙌

---

## 🔍 What it actually checks

| | |
|---|---|
| 💻 **This PC** | Windows version, last restart |
| 🌐 **Network** | Cable / Wi-Fi, IP address, router, network type |
| 🧱 **Firewall & security** | Windows Firewall, blocking rules, antivirus |
| ⚙️ **Windows services** | The services needed to open shared folders |
| 🖥️ **Server** | Finding the server by name, ping, file-sharing port, clock |
| 📁 **Shared folder** | Opening, writing, speed, mapped drive, saved logins |
| 📊 **Sage** | Installed? Running? Data folder reachable? **Is Sage's settings file (`DATAPATH`) pointing to the right place?** |
| ☁️ **Internet** | Optional |

---

## 🆘 Little hiccups

**"Windows protected your PC" (blue box)**
Click **More info → Run anyway**. Or repeat **Step 2** (Unblock) with a fresh download.

**The black window flashes and closes straight away**
The files were probably not unblocked. Right-click each `.bat` file → **Properties** → tick **Unblock** → **OK**.

**"Something went wrong showing the result"**
Make sure you have the latest version from this page (v1.2.0 or newer). Older versions had a bug on some PCs.

**The result says Sage's data path is wrong**
On that PC, Sage is looking for the company data in the wrong place. Send the report to IT. The PDF says exactly which line to fix.

**Don't use "Run as administrator"**
Just double-click normally. Admin mode can't see the user's mapped drives, so the results would be wrong.

---

## 🔒 Privacy

- The password is only used to sign in to the server. It's **never** shown, put in the report or saved in any file.
- If **"Remember on this computer"** is ticked, Windows keeps it safely in its own Credential Manager, for that user only.
- The report only contains technical details about the connection. Reports are kept in `C:\SageNetCheck\Reports` (the last 20).

---

<p align="center">Made with ☕ and a lot of <code>ping</code> in Lagos 🇳🇬</p>
