# Profiles and parental control

Part of the [user guide](README.md). Each member of the household has a profile on the TV, with its
own resume points, theme and subtitle settings. A **child profile** only shows the movies and series
that suit its age, and only a code lets anyone leave it.

## Creating a profile

1. Start DVL: « Who is watching? » shows. From the app, go up to your name at the top of the screen,
   press OK, then choose « Switch profile ».
2. Choose « Add a profile ».
3. Type a name (a keyboard is needed for this step), choose an image, then « Save ».

To rename or delete a profile, choose « Manage profiles », then the profile.

## Creating a child profile

In the form of the profile, new or not:

1. Turn on « Child profile ».
2. Choose the **maximum rating** with Left and Right: « All ages », « 10 », « 12 » or « 16 ».
3. Type a **code** of 4 digits, then the same code again. With a keyboard, use the digit keys. With
   the phone or a remote: Up and Down change the digit, Right goes to the next one, OK confirms.
4. « Save ».

The card of the profile then shows « Child ». At least one profile must stay an adult one.

Choose a code the child cannot guess, and type it out of sight: the digits are hidden once typed, but a
digit chosen with Up and Down shows until you go on to the next one, and is read out if a screen
reader or the speech of DVL is on.

## When the code is asked

| What | Code |
|---|---|
| Open the child profile | No |
| Leave it for any other profile, also after DVL was closed and started again | Yes |
| Change it or delete it, from an adult profile | Yes |
| Add, change or delete any profile from a child profile | Not possible: leave the child profile first |

After 5 wrong codes, wait 5 minutes before the next try. The message says how long.

To change the rating or the code later: leave the child profile, then « Manage profiles », the child
profile, « New code » twice, « Save », and the present code.

## What a child does not see

- The movies and series **above the maximum rating**.
- The movies and series **without a rating**, and the videos DVL did not recognise. DVL cannot know
  whether they suit a child.

They are hidden everywhere: on the home screen, in the lists, and from the phone.

The ratings come from TMDB, an online movie database. **Without a TMDB token, no movie has a rating: a
child profile then shows no movie and no series at all.** The token is free and is set by the person
who installs DVL ([configuration](../daemon/configuration.md), `TMDB_READ_TOKEN`).

## What stays open to a child

- **All the music**: it has no age rating.
- The theme and the subtitle settings of its own profile.

## When the code is forgotten

The code cannot be shown again, but it can be replaced on the computer that runs DVL. Open a terminal
and type, with the name of the child profile between quotes:

- Windows (PowerShell): `& "C:\Program Files\DVL\mediad.exe" set-child-code "Tom"`
- Linux: `/opt/dvl/mediad set-child-code "Tom"`

If DVL was installed only for you on Windows, use the folder chosen during the installation instead. Type
the new code twice: nothing shows while you type. DVL can stay open.

## What it does not protect from

The parental control hides content in DVL, on the TV and on the phone. It does not protect from
someone who uses the computer itself:

- the movies are ordinary files: whoever can open their folder can play them with another program;
- whoever can open a terminal can replace the code, as above, or open the data of DVL.

If a child uses this computer for something else than DVL, give the child a Windows or Linux account
that cannot open the folders of the movies.
