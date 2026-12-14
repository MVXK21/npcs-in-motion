# Credits

## NGLA Map and Tracking Overhaul (MVXK21)
The offline generator in `tools/generator/` is forked from NGLA's generator: the ESM reader, load-order merging, town detection, interior routes, quest-gated doors and road network extraction. Same author as this mod.

## Living Morrowind (MVXK21)
Load-order fallback for MO2 profiles, landmass/region mapping, and NPC record helpers are adapted from Living Morrowind. Same author as this mod.

## Sentient Morrowind (BooskTheBold)
Living Morrowind is built on *Sentient Morrowind* (open permissions): https://www.nexusmods.com/morrowind/mods/60221. Any helper taken from its `sent_*` scripts is credited to BooskTheBold.

## (OpenMW) Lua NPC Schedule (Foxunder)
https://www.nexusmods.com/morrowind/mods/58635 by [Foxunder](https://www.nexusmods.com/morrowind/users/6693886).
The list of NPC record-ID patterns that keep guards, Ordinators, archers, slaves and similar NPCs at their posts (`EXEMPT_ID` in `NpcsInMotion/scripts/npcsinmotion/global.lua`) is adapted from its `EXEMPT_PATTERNS`. No other code from it is used. Npcs in Motion also checks Lua NPC Schedule's public interface (`I.NPCSchedule.isBusy`) so the two mods don't fight over an NPC.
Its permissions allow use with credit and forbid use in mods that are sold. Npcs in Motion is free and is not monetized in any form.

## Go Home! (johnnyhostile)
https://modding-openmw.gitlab.io/go-home/ by [johnnyhostile](https://www.nexusmods.com/profile/johnnyhostile).
Lua NPC Schedule credits its exemption data to Go Home!, so the patterns above originate there. Go Home! is MIT-licensed; its notice, as distributed with Lua NPC Schedule:

```
MIT License

Copyright (c) 2024 Go Home! Authors

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```
