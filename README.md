# Simple Bipod

A RavenScript weapon behaviour for Ravenfield bipods.

- **Aim to deploy.** Aim with something solid within leg reach straight below the bipod (the ground when prone, a wall top, a sill or a sandbag), hold still for `detectionDelay` (0.2 s by default), and the legs deploy. Nothing deploys without aiming, and aiming with nothing under the legs deploys nothing. Stance does not matter, only what is under the legs.
- **Deployed means mounted.** The gun settles onto its legs at the surface height and stays planted there. Turning swings you around the bipod, like a turret: the bipod is the pivot and your body walks around it. Recoil and spread drop.
- **Optional stationary reload.** A reload puts the player into a crouch (or prone) and roots them until it ends.

The script affects only the player's own first-person weapon. Bots and third-person copies ignore it.

## Setup

1. Put `SimpleBipod.lua` in your project. The file name must stay `SimpleBipod.lua`.
2. On the **weapon root** (the object with the `Weapon` component), add:
   - a **Scripted Behaviour** with Source = `SimpleBipod.lua` and Behaviour = `SimpleBipod`;
   - a **Data Container** for the keys below. Every key is optional.
3. Add one object named `BipodObject` under the weapon root, at the point where the legs join the gun in the **aim pose**, right above the feet. Parent it to whatever carries the legs: the weapon root when the legs hang from it, or the animated gun body when the legs are part of the gun model. The script pins this point to the surface, so whatever it is parented to stays planted too, also through fire, bolt and reload animations. Without it the bipod is off (stationary reload still works).
   - Tip: copy the gun mesh's `Transform` (right-click > Copy Component) and paste its values onto `BipodObject`, then slide it into place.
4. Leave **Keep Scripts On Third Person** off. The script does not need it.
5. Optional: animate the legs and hands (see "Animator setup").

## Data Container keys

| Key | Type | Default | Meaning |
|---|---|---|---|
| `detectionDelay` | Float | 0.2 | Seconds you must aim, stand still and have a surface under the legs before the bipod deploys. Losing the surface folds it after a fixed 0.15 s. |
| `raycastDistance` | Float | 0.5 | Leg length in meters: from `BipodObject` down to the feet. A surface deploys the bipod only within this distance below `BipodObject`, and the gun then mounts this high above it. |
| `bipodKickbackMultiplier` | Float | 1 | Multiplies base and random kickback while mounted. The bipod never slides back, but the gun still rocks around it (muzzle climb, which also moves the shots) and the view still kicks; both scale with this value. |
| `bipodSnapMultiplier` | Float | 1 | Multiplies the recoil snap while mounted. |
| `bipodSpreadMultiplier` | Float | 1 | Multiplies the follow-up spread caps (aim and hip) while mounted. It does not change first-shot spread. |
| `mountYawLimit` | Float | 180 | Degrees you can turn left or right while mounted. 180 is a full circle. |
| `mountPitchLimit` | Float | 20 | Degrees you can look up or down while mounted. |
| `mountSensitivityMultiplier` | Float | 1 | Multiplies aim sensitivity while mounted, for a heavier traverse. |
| `enableStationaryReload` | Bool | false | A reload forces a crouch and roots the player. Works without `BipodObject`. |
| `forceProneReload` | Bool | false | Stationary reload goes prone instead of crouched. |
| `stateParameterName` | String | none | Animator Int for the legs. Missing or empty: no leg animation. |
| `stateValues` | String | `0 1` | Two whole numbers separated by a space: the Int value for folded, then for deployed. Anything else uses `0 1`. |
| `deployParameterName` | String | none | Animator Trigger set when the bipod deploys (hand animation). Missing or empty: none. |
| `undeployParameterName` | String | none | Animator Trigger set when the bipod folds. Missing or empty: none. |

Multipliers are fractions: 0.5 halves the value. Negative distances and limits count as 0.

### Upgrading from the previous version

Swap the script and keep the weapon's data. `detectionDelay` and `stateValues` keep working, but `detectionDelay` is now how long you hold the aim, so a value of 1 means a 1 s wait.

The one value to change is `raycastDistance`. The previous version used it as a detection range, often 0.7 m, but here it is the leg length, so an old value floats the gun above the ground. Set it to the distance from `BipodObject` down to the deployed foot, measured in the aim pose.

## Mounting

- **Mount:** aim, stand still (at most 0.5 m/s), and hold the aim for `detectionDelay` with a surface under the bipod. The script casts one ray straight down from `BipodObject`, `raycastDistance` long. If it hits, the gun rises so the feet sit on the surface. Prone on flat ground, or standing or crouched with a wall top within leg reach under the bipod, both deploy. Standing in the open never deploys.
- **Rejected when** the surface is steeper than about 45 degrees, the raised eye would be inside geometry, or the line from the eye to the bipod passes through geometry (for example, crouched behind a wall taller than the gun).
- **While mounted:** the gun stays on the pivot and the eye rises so the legs sit on the surface. Turning moves your body around the pivot (with collisions, like walking), so the eye stays the same distance behind the bipod. A wall or object that blocks your body stops the turn there, like a turret's traverse stop. The bipod point is pinned to the surface every frame: recoil, weapon sway and camera kick rock the gun around the bipod and shake the view, but the legs never slide. Lean is off while mounted. The view stays within the yaw and pitch limits, and the multipliers apply. The weapon's stats are read at each mount and restored at the unmount.
- **The mount ends** when:
  - aim is released for more than 0.3 s (quick re-aims and reloads keep it);
  - a movement key is pressed (not while a stationary reload locks movement), or the player jumps, falls over or enters a seat;
  - the surface under the legs disappears for more than 0.15 s;
  - the eye drifts more than 0.3 m up or down (a stance change does this), or would enter geometry;
  - the weapon is holstered.
- **After the mount** the legs fold and the eye damps back over about 0.15 s. On a weapon switch or death the eye snaps back at once.
- No mount starts during a reload. The `detectionDelay` wait starts fresh after it.
- A long gun moves the eye further when pitching. That is how a pivot works: with the bipod 1.1 m ahead of the eye, 20 degrees of pitch moves the eye about 0.38 m up or down. Turning moves your body on a circle of the same radius, so a full turn needs that much free space around the bipod.

## Stationary reload

- On reload start, on foot only (not seated, on a ladder, swimming, fallen over or under a parachute), the script lowers the stance to crouch (or prone with `forceProneReload`) if the player is higher, and blocks walking, jumping and stance changes.
- A mounted reload keeps the current stance and the mount.
- Everything is restored when the reload ends, on a weapon switch, on seat entry and on death. The script restores the values the game had before, so other mods that set these flags are not overwritten.
- After the reload the game's own input decides the stance again. Without a crouch input, the player stands up.

## Animator setup

The bipod is either folded or deployed. The script tells the Animator when that changes:

- **Legs:** the Int named in `stateParameterName` gets the folded or deployed value from `stateValues` (0 and 1 by default). The script also sets the folded value when the weapon is drawn.
- **Hands (optional):** the Trigger named in `deployParameterName` fires when the bipod deploys, and the one in `undeployParameterName` when it folds. No trigger fires during a reload or when the weapon is put away.

To build it:

1. In the Animator's Parameters tab, add an `Int` named like `stateParameterName`, and, for hand animations, two `Trigger`s named like `deployParameterName` and `undeployParameterName`.
2. **Legs layer:** add a layer with weight 1. Give it two states with static clips, Folded and Deployed (Write Defaults off on both, so the layer moves only the legs). Connect them both ways: the transition to Folded needs the Int to equal your first `stateValues` number, the transition to Deployed needs your second.
3. **Hands (optional):** in the main layer, add a Deploying state and an Undeploying state. Transition into each from `Any State` on its Trigger, and from each back to your hip state.

## Notes and limits

- The game's own prone bonus (kickback 0.6, follow-up spread 0.5 by default) stacks with the bipod multipliers. Tune for both.
- An animation that moves the gun body (fire, bolt cycle, reload) keeps `BipodObject` in place only if `BipodObject` rides that body. Its turn around the bipod stays, so legs fixed to that body swing a little.
- The legs animate only in first person. Third-person models and bots show the prefab pose.
- Mounting moves the player's body, the first-person camera and the weapon root. Another script that also moves them fights it; such a script should skip a weapon whose `SimpleBipod` reports `isMounted`.
- In third person, the body follows the turn but not the height lift (up to `raycastDistance`).

## Credits

By Panchuet. Huge thanks to ProfessionalDebil for the massive help with the original version.
