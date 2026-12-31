# LifeNPC — Dynamic NPC Reactions & Collisions

![Game](https://img.shields.io/badge/Game-Cyberpunk%202077%20(2.3%2B)-fcee0a?style=flat-square)
![Version](https://img.shields.io/badge/Version-1.0.6-00f0ff?style=flat-square)
![Languages](https://img.shields.io/badge/Languages-17%20Built--In-ff003c?style=flat-square)
![Author](https://img.shields.io/badge/Author-AldheBaran-blueviolet?style=flat-square)

**LifeNPC** makes Night City's streets feel more alive by giving pedestrians real-time reactions, head/eye tracking, voice lines, and physical bump collisions when V walks near them—without disrupting quests, vendors, or NCPD behavior.

- **Author:** AldheBaran ([Nexus Mods](https://nexusmods.com "AldheBaraan Nexus Mods") · [YouTube @AldheBaranCP2077](https://youtube.com "AldheBaranCP2077 YouTube"))

---

## Features

* **Built-In Multi-Language Menu (17 Languages):** Switch languages live inside *Native Settings UI* with zero extra files:
  * *English, Español, Português (BR), Français, Deutsch, Italiano, Polski, Русский, Українська, Čeština, Magyar, Türkçe, 简体中文, 繁體中文, 日本語, 한국어, Hindi.*
* **Dynamic Proximity Reactions:**
  * **Friendly Greeting:** Nearby NPCs turn their head and eyes toward V and greet naturally.
  * **Night City Street Attitude:** Gritty, sarcastic, and provocative street remarks.
  * **Fear & Quick Turn-Away:** Pedestrians panic, turn around, and sprint 5 meters away.
  * **Step Aside in Fear:** NPCs nervously step 2 meters aside to let V pass.
* **Physical Collision Barrier & Bump Knockdown:** Prevents V and crowds from phasing through each other, with adjustable knockdown chance (0–10) and **Body Attribute Resistance** (up to -50% at Body 20).
* **Natural Head & Eye Tracking + 3rd-Person Camera Look-At:** NPCs smoothly track V, and V turns her head toward the camera when using third-person mods.
* **Quest & Scene Safe:** Automatically pauses during AMM poses, custom workspots, active dialogues, takedowns, and body carrying.

---

## Requirements

1. [Cyber Engine Tweaks (CET)](https://nexusmods.com "Cyber Engine Tweaks Nexus Mods")
2. [Native Settings UI](https://nexusmods.com "Native Settings UI Nexus Mods")

---

## Installation

1. Install via **Mod Organizer 2** / **Vortex**, or extract the `bin` folder directly into your main **Cyberpunk 2077** directory.
2. Confirm the script is located at:
   `Cyberpunk 2077/bin/x64/plugins/cyber_engine_tweaks/mods/LifeNPC/init.lua`
3. Launch the game, open **Settings > Mods > LifeNPC**, and select your language at the top of the menu.

*(Note: After changing the language, close and reopen the **LifeNPC** tab in Native Settings UI to refresh all labels).*

---

## Uninstallation

Delete the `LifeNPC` folder from `bin/x64/plugins/cyber_engine_tweaks/mods/` (and remove `config.json` from MO2's `Overwrite` folder if using Mod Organizer 2).
