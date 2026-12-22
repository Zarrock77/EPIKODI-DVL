# Posters and film information

Part of the [user guide](README.md). DVL reads your folders on its own: the library first shows the
titles it finds in the names of the files, then the posters, synopses, casts and ratings, which come
from [TMDB](https://www.themoviedb.org/), a free online database. There is nothing to set: DVL comes
with what it needs to ask TMDB.

## Fetching the information

The information is fetched after each **scan**, the reading of a source, and adding a source scans it.
So the posters come on their own once you have added a source:

1. Add a source: Settings, « Sources » tab, « Manage the sources », « Add a source », then a folder of
   this computer or the shared folder of a NAS ([adding a network share](network-share.md)).
2. The scan runs, then « Fetching the information and the posters… » shows under the source. You can
   leave the page meanwhile: the posters appear in the library once they are all there.

After adding, renaming or deleting files in a folder, choose « Scan again » on its source. Scanning
again never loses where you stopped in a film, nor what you watched.

## When information is missing

The sources page says why, under each source:

| Message | What to do |
|---|---|
| Information missing: TMDB refused the token of DVL | Install the latest version of DVL: it carries a new token. If you set [your own token](#your-own-tmdb-token-optional), check on TMDB that it is still valid and that it was copied whole, then « Scan again ». What was already fetched is kept |
| Information incomplete: some of it could not be fetched from TMDB | Check the internet connection, then « Scan again » later. What was already fetched is kept |
| Information and posters up to date, but a film has none | TMDB does not know the title DVL reads in the name of the file. Rename the file with the title and the year, such as `Sintel (2010).mkv`, then « Scan again » |
| Information missing: no TMDB token is set | Only a DVL started from its sources, or built without the token of the project, says this. Install DVL from its package ([installing](install.md)), or set [your own token](#your-own-tmdb-token-optional), then « Scan again » |

Without internet, DVL keeps working with what it already fetched, for up to 6 months (see below).

## Information kept 6 months at most

TMDB lets DVL keep its information 6 months at most. DVL fetches it again on its own before then,
while it is open and connected to the internet: there is nothing to do.

If DVL could not reach TMDB for 6 months (no internet, or a token TMDB refuses), it removes the
posters, synopses and ratings. The films and series keep the names of their files, and you keep where
you stopped in each of them. A film that loses its age rating is hidden from child profiles until it
gets one again. Everything comes back on its own once DVL reaches TMDB again.

## Your own TMDB token (optional)

You do not need this to get the posters. A personal token is only useful when TMDB refuses the token
of DVL and no newer version is out yet, or for a DVL started from its sources. DVL then uses your
token instead of its own.

### Getting a token

1. Create a free account on <https://www.themoviedb.org/> and sign in.
2. Open *Settings*, *API* (<https://www.themoviedb.org/settings/api>) and ask for a key for personal use.
3. Copy the **API Read Access Token**, the long one. The short « API Key » does not work.

Keep it for yourself, like a password: do not publish it or send it to anyone.

### Giving it to DVL

DVL reads the token from an environment variable named `TMDB_READ_TOKEN` when it starts. It cannot be
typed in DVL yet.

**Windows**:

1. Quit DVL.
2. In the Start menu, type « environment variables » and open *Edit environment variables for your
   account*.
3. Under *User variables*, choose *New*. Name: `TMDB_READ_TOKEN`. Value: the token. Then *OK* twice.
4. Start DVL again from the Start menu.

**Linux**: add this line at the end of the file `.profile` of your home folder, then log out and in
again (these steps have not been tried on Linux yet):

```
export TMDB_READ_TOKEN="paste the token here"
```

Then choose « Scan again » on each source. To go back to the token of DVL, delete the variable and
start DVL again.

This product uses TMDB and the TMDB APIs but is not endorsed, certified, or otherwise approved by
TMDB. The TMDB logo and this notice are also in Settings, « Credits ».
