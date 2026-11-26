"""Profiles of the household (#130), and later playback resume (#123) and parental control (#131).

The avatars are images shipped with the daemon, in `avatars/`: the DVL app icon and animal faces from
Twemoji (CC BY 4.0, credited in docs/daemon/profiles.md). A profile without one shows its initial.
"""

from pathlib import Path

AVATAR_FOLDER = Path(__file__).parent / "avatars"

# Avatar name (its file is <name>.svg) -> spoken label, in the order a client offers them.
AVATARS = {
    "dvl": "DVL logo",
    "fox": "Fox",
    "owl": "Owl",
    "cat": "Cat",
    "dog": "Dog",
    "panda": "Panda",
    "tiger": "Tiger",
    "koala": "Koala",
    "frog": "Frog",
    "rabbit": "Rabbit",
    "lion": "Lion",
    "bear": "Bear",
    "penguin": "Penguin",
}
