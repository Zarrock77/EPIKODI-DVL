# Adding a network share

Part of the [user guide](README.md). DVL can play the films and series of a NAS, or of any shared
folder of the home network, without copying them to the PC.

## What the share needs

DVL reads shares over **WebDAV**, an HTTP protocol most NAS offer, often switched off by default:

- **Synology**: install the « WebDAV Server » package, switch on HTTP (port 5005).
- **QNAP**: Control Panel, Network & File Services, Win/Mac/NFS/WebDAV, WebDAV tab.
- **TrueNAS**: the WebDAV service. **Nextcloud** and **ownCloud** serve WebDAV out of the box.

A NAS that only offers SMB (a Windows « shared folder ») cannot be added as a share. On Windows, map
the shared folder to a drive letter (File Explorer, « Map network drive »), then add that drive as a
**folder of this computer**. The reasons are in [ADR 0009](../adr/0009-network-share-protocol.md).

## Adding it

1. Settings, « Sources » tab, « Manage the sources », then « Add a source » (or « Add a source » on an
   empty library).
2. Choose « A network share (WebDAV) ».
3. Type the **address** of the shared folder, for example `http://192.168.1.20:5005/media`.
4. If the share asks for a login, type the **user name** and the **password**. The password stays
   hidden; choose « Show the password » to check what you typed.
5. The **name** is the one the library shows: the address's host until you type another.
6. Choose what the share holds: movies, series, or both.
7. « Test the connection » checks the share without adding it. « Add the share » checks it again,
   adds it, and starts reading its files: the sources page shows the progress.

Only the arrows, Enter and Back are needed. Back leaves without adding anything, except while the
share is being added: the form then asks you to wait for the answer.

## When the test fails

The message under the field says what to do:

| Message | What to check |
|---|---|
| Login refused | The user name and the password, and that this user may open the folder. Some NAS also answer this for a folder that does not exist: check the path too |
| Unreachable | The address, that the NAS is on and on the same network. An `https` address with a self-signed certificate is refused: use the `http` address of the NAS |
| Not a share | The path of the shared folder, and that the WebDAV service of the NAS is on |

## Good to know

- Playing a film needs the PC and the NAS on the same network; DVL streams the file from the NAS, it
  does not copy it.
- Until secure storage of the login is delivered, a share with a login must be added again after DVL
  restarts ([known limits](../daemon/known-limits.md)).
