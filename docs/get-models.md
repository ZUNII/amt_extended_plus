# How to get the models

You do this once, on your own Windows PC, **also if your server is somewhere else** and you reach it only by FTP. It takes a few minutes and you do not need to know anything about programming.

**Why is it necessary?** *One smooth object* and the objects for the edge need some models of GTA San Andreas. They belong to
Rockstar Games, so nobody may offer them here for download. But you have them already: they are inside of your game. A small
program, `get_models.py`, takes them out. It only reads your game and changes nothing in it.

**What you need**

- GTA San Andreas for PC, the original one that you also use for MTA. The *Definitive Edition* does not work.
- Python. That is a free program which can run files that end with `.py`.

## Step 1: Install Python

1. Open <https://www.python.org/downloads/>.
2. Click on the big button **Download Python** and open the file that was downloaded.
3. If you see a box **Add python.exe to PATH** at the bottom of the window, tick it.
4. Install it and close the window at the end.

You already have Python 3.8 or newer? Then go on with step 2.

## Step 2: Download AMT Extended+

1. Open the [main page](https://github.com/ZUNII/amt_extended_plus) of AMT Extended+.
2. Click on the green button **Code**, then on **Download ZIP**.
3. Right-click the ZIP file and choose **Extract All**. This is important: the program does not work inside of the ZIP file.
4. Open the new folder until you see `meta.xml`. Sometimes there is one more folder inside of the first one.
5. Go back one folder and rename the folder that contains `meta.xml` to `amt_extended_plus`.

It has to look like this:

```
amt_extended_plus
├── meta.xml
├── smooth
├── tools
│   └── get_models.py
└── ... (more files)
```

## Step 3: Start the program

1. Open the folder `tools`.
2. Double-click `get_models.py`. Windows may show only `get_models`. A black window opens.
3. Usually it finds your game by itself:

   ```
   GTA San Andreas was found here:

       C:\Games\GTA San Andreas

   Press Enter to use it, or type another folder and press Enter.
   ```

   If the folder is right, just press **Enter**.
4. If it asks for the folder instead: open the Explorer, find the folder with `gta_sa.exe` and pull this folder with the
   mouse into the black window. Then click on the black window and press **Enter**.

   *Steam:* right-click the game in your library, then **Manage** and **Browse local files**. That opens the right folder.

## Step 4: Check it

After a few seconds the window shows a list of files, and at the end:

```
Done. All models are in the folder "smooth".
```

Press **Enter** to close it. In the folder `smooth` there are now 18 new files, such as `3458.dff` and `edge.txd`. The program
has also added them to `meta.xml`, you do not have to change anything yourself.

## Step 5: Put it on your server

- The server runs on your own PC: [5a](#5a-the-server-runs-on-your-pc)
- You rented the server, or reach it only by FTP or SFTP: [5b](#5b-the-server-is-reached-by-ftp)

### 5a: The server runs on your PC

Copy the whole folder `amt_extended_plus` into `server/mods/deathmatch/resources` in the folder of MTA. Go on with step 6.

### 5b: The server is reached by FTP

**You never run `get_models.py` on the server.** It needs your game, and that is on your PC. So you do steps 1 to 4 on your PC
and then upload the finished folder. The server needs neither Python nor GTA San Andreas.

You need a program for FTP. This guide uses [FileZilla Client](https://filezilla-project.org/), it is free. WinSCP and others
work the same way.

1. Look up the FTP access in the web panel of your host. You need the **host** (address), the **user name**, the **password**
   and the **port**. The port is mostly 21 for FTP and 22 for SFTP.
2. Open FileZilla and type them into the fields at the top. For SFTP write `sftp://` in front of the host. Click on
   **Quickconnect**.
3. The left side shows your PC, the right side shows the server. On the **right side** open the folder with the resources. It
   is mostly `mods/deathmatch/resources`. With some hosts it has other folders in front of it, but it always ends with
   `resources`.
4. On the **left side** open the place where your folder `amt_extended_plus` is, for example the desktop.
5. In the menu choose **Transfer**, **Transfer type**, **Binary**. The models would be damaged if they were sent as text.
6. Pull the folder `amt_extended_plus` from the left side to the right side. Wait until the list of files at the bottom is
   empty and **Failed transfers** shows no files.
7. Open the folder `amt_extended_plus/smooth` on the right side. The 18 new files must be there too.

**AMT Extended+ is on the server already, only the models are missing?** Do steps 1 to 4 on your PC with the same version. Then
upload only these two things and overwrite the old ones:

- the folder `smooth`
- the file `meta.xml`. Do not forget it: without it the server does not send the models to the players.

## Step 6: Start it

Type into the console of the server:

```
refresh
aclrequest allow amt_extended_plus all
start amt_extended_plus
```

If it was running already, type `restart amt_extended_plus` instead of the last line.

**Where is the console?** On your own PC it is the black window of the server. With a rented server it is in the web panel of
your host, mostly called *Console*. There is no console? Join the server, log in as an admin with `/login`, press **F8** and
type the same lines there.

Done. Join the server, open the map editor and press **F7**.

## If something does not work

| What you see | What to do |
| --- | --- |
| Windows asks how to open the file, or a text editor opens | Python is not installed, repeat step 1. If it is: right-click the file, **Open with**, **Python** |
| The Microsoft Store opens | Python is not installed, repeat step 1 |
| *The other files of AMT Extended+ are missing* | You started the file inside of the ZIP file, or copied it somewhere else. Repeat step 2 from number 3 on |
| *There is no models\gta3.img in this folder* | That is not the folder of the game. Look for the one with `gta_sa.exe` |
| *... is missing in gta3.img* | Your game was changed by mods. Use an unchanged copy of the game for this step |
| *Permission denied* in the black window | Move the folder `amt_extended_plus` to your desktop and try again |
| You look for a way to start the program on the FTP server | That is not possible and not necessary. Start it on your PC and upload the result, see [5b](#5b-the-server-is-reached-by-ftp) |
| The upload stops, or *Permission denied* in FileZilla | Stop the resource first with `stop amt_extended_plus`, then upload again. If it stays like that, ask your host |
| It works, but the smooth objects are missing in the game | Check that the 18 files are in the folder `smooth` **on the server** and that you uploaded the new `meta.xml` too. Then type `refresh` and `restart amt_extended_plus` |

Something else? Please [open an issue](https://github.com/ZUNII/amt_extended_plus/issues) with the text from the black window.

## For people who like the command line

```
python tools/get_models.py "C:/Games/GTA San Andreas"
```

The program asks nothing if you give it the folder.

After an update of AMT Extended+ with a new `meta.xml`, run it again on your PC: it adds the models to the new file. Then upload
the folder again.
