# SimpleBipod.lua
This script lets players press a key to deploy a weapon's bipod on the ground, a wall top or any other surface under its legs, and press it again to fold it. When deployed, the weapon rests on its legs with less recoil and spread, and turning swings the player around the bipod like a turret. It can also make reloads stationary.

## Step 1: Component Setup
1. Select the main (root) game object of your weapon in Unity
2. Add a `Scripted Behaviour` component to it
3. Add a `Data Container` component to the same object
4. Set the Source of the Scripted Behaviour to your script file. The file must be named exactly `SimpleBipod.lua`
5. Leave `Keep Scripts On Third Person` off in the `Weapon` script. The bipod works only for the player
6. Create a child GameObject under your weapon and name it exactly `BipodObject`. Place it where the legs join the weapon in the aim pose, right above the feet. Parent it to whatever carries the legs: the weapon root, or the animated gun body if the legs are part of the gun model. Tip: right-click your gun mesh's `Transform` component and select `Copy Component`, then right-click the `Transform` of `BipodObject` and select `Paste Component Values`, and slide it into place. Without `BipodObject` the bipod is off, but stationary reload still works

## Step 2: Data Container Setup
Open your Data Container and add these 14 keys exactly as written:
- `raycastDistance` — **Float**
  - Leg length in meters, from `BipodObject` straight down to the feet with the legs deployed (e.g., `0.3`). A surface deploys the bipod only within this distance below `BipodObject`, and the weapon then rests this high above it. **Never set it above `0.4`:** a higher value lifts the weapon and camera into the air when the bipod deploys, and can deploy it while crouched
- `deployKeybind` — **String**
  - The lowercase letter the player presses to deploy the bipod and presses again to fold it (like `f`). It deploys only while the player stands still with a surface under the legs. Moving or losing the surface folds it at once
- `bipodKickbackMultiplier` — **Float**
  - Multiplier applied to the weapon's base and random kickback while deployed (e.g., `0.5` for 50% kickback). The bipod never slides back, but the weapon still rocks around it and the view still kicks
- `bipodSnapMultiplier` — **Float**
  - Multiplier applied to the weapon's recoil snap while deployed (e.g., `0.5` for 50% snap)
- `bipodSpreadMultiplier` — **Float**
  - Multiplier applied to the follow-up spread caps (aim and hip) while deployed (e.g., `0.5` for 50% spread cap). First-shot spread does not change
- `mountYawLimit` — **Float**
  - Degrees the player can turn left or right while deployed. `180` is a full circle
- `mountPitchLimit` — **Float**
  - Degrees the player can look up or down while deployed (e.g., `20`)
- `mountSensitivityMultiplier` — **Float**
  - Multiplier applied to aim sensitivity while deployed, for a heavier traverse (e.g., `0.5` for 50% sensitivity)
- `enableStationaryReload` — **Bool**
  - True (Checked): A reload forces a crouch and roots the player until it ends. False (Unchecked): Reloads work as normal
- `forceProneReload` — **Bool**
  - True (Checked): The stationary reload goes prone. False (Unchecked): It goes into a crouch
- `deployParameterName` — **String**
  - The exact name of the Trigger parameter you will make in your Animator for the deploying hand animation (Step 3). Leave it out for no hand animation
- `undeployParameterName` — **String**
  - The exact name of the Trigger parameter you will make in your Animator for the folding hand animation (Step 3). Leave it out for no hand animation
- `stateParameterName` — **String**
  - The exact name of the Int parameter you will make in your Animator (Step 3). Leave it out for no leg animation
- `stateValues` — **String**
  - Two numbers separated by a single space (like `0 1`). The first number is for Folded (State 0), and the second number is for Deployed (State 1)

## Step 3: Animator Setup
Open your Animator's Parameters tab and add three new entries:
1. A `Trigger` parameter. Name it exactly what you typed in `deployParameterName`
2. A `Trigger` parameter. Name it exactly what you typed in `undeployParameterName`
3. An `Int` (Integer) parameter. Name it exactly what you typed in `stateParameterName`

### The Physical Bipod Legs
1. Create a new Animator Layer for the gun's legs. Click the layer's gear icon and set Weight to `1` and Blending to `Override`
2. Create two states in this layer: one static animation clip for the Folded position, and one for the Deployed position. Turn off `Write Defaults` on both states, so the layer moves only the legs
3. Make transition arrows connecting the two states to each other
4. Click the transition arrow going to the Folded state. Under Conditions, set your Int parameter to Equals your first number (e.g., `0`)
5. Click the transition arrow going to the Deployed state. Set the condition to Equals your second number (e.g., `1`)

### The Hand Animations
1. In your main animation layer, create two new states: one for your "Deploying Hand" animation, and one for your "Undeploying Hand" animation
2. Create a transition line from `Any State` into your "Deploying Hand" state
3. Under Conditions for that transition, add your Deploy Trigger parameter
4. Create a transition line from `Any State` into your "Undeploying Hand" state
5. Under Conditions for that transition, add your Undeploy Trigger parameter
6. Create transition lines from both hand animation states back to your `Hip State`

## Credits
Huge huge thanks to ProfessionalDebil for the massive help
