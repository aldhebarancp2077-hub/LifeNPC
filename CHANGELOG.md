# Changelog

All notable changes to **LifeNPC** are documented in this file.

## - Hotfix
### Fixed
- **Body Carrying & Takedown Physics:** Automatically pauses physical collision barriers while V is grabbing enemies (takedowns) or carrying unconscious/dead bodies, and excludes defeated or mounted bodies from proximity checks.
- **Quest & Dialogue NPC Protection:** Strengthened NPC eligibility filters to strictly ignore characters in active dialogues (`IsInDialogue`), quest roles, or active workspots.

##
### Changed
- **Code Cleanup & Stability:** Refined internal reaction checks and eliminated minor script glitches while preserving 100% of existing features.

##
### Added
- **Night City Street Attitude (0–10):** Added a dedicated probability slider for gritty, sarcastic, and provocative street remarks across all 17 languages.
- **Body Attribute Resistance (Max -50%):** Added an optional toggle where V's Body attribute scales down bump knockdown chance by up to 50% at Body 20.
- **Dynamic Camera Look-At (3rd-Person):** V naturally turns her head and looks toward the camera when using third-person mods.
### Fixed
- **Head & Eye Tracking:** Fixed look-at targeting to aim at V's head height with continuous gaze refreshing.

##
### Added
- **Sprinting Bump & Pushback:** Sprinting into pedestrians physically pushes NPCs back instead of knocking V down every time.
### Fixed
- **NPC Movement:** Fixed a `WorldPosition` coordinate conversion issue so NPCs properly step aside and flee.
- **Native Settings UI Compatibility:** Isolated language refresh logic to avoid tab conflicts with other CET mods like *RealTimeHUD*.

##
### Added
- **Automatic Pose & Scene Pause:** Automatically pauses NPC voice reactions and physical collisions during *Appearance Menu Mod (AMM)* poses, custom workspots, cutscenes, and third-party animation mods.

##
### Added
- Initial release with dynamic proximity reactions, physical collision barrier, head/eye tracking, and built-in 17-language selector.
