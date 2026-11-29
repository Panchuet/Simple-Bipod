behaviour("SimpleBipod")

local ANCHOR_NAME = "BipodObject"
local DEFAULT_RAYCAST_DISTANCE = 0.5
local DEFAULT_YAW_LIMIT = 180
local DEFAULT_PITCH_LIMIT = 20
local DEFAULT_DETECTION_DELAY = 0.2
local DEFAULT_FOLDED_STATE = 0
local DEFAULT_DEPLOYED_STATE = 1
local STATE_VALUES_PATTERN = "^%s*(-?%d+)%s+(-?%d+)%s*$"

local AIM_GRACE = 0.3
local SUPPORT_GRACE = 0.15
local MAX_SPEED = 0.5
local MIN_NORMAL_Y = 0.7
local PROBE_LIFT = 0.1
local EYE_TOLERANCE = 0.3
local EYE_RADIUS = 0.1
local SWING_TOLERANCE = 0.05
local GROUND_STICK = 0.05
local OFFSET_SMOOTHING = 0.00000001
local OFFSET_SETTLED = 0.001
local HORIZON_ANGLE = 90

local STANCE_RANK = {
    [Stance.Stand] = 0,
    [Stance.Crouch] = 1,
    [Stance.Prone] = 2,
}

function SimpleBipod:Start()
    self.weapon = self.gameObject.GetComponent(Weapon)
    if not self.weapon or not self.weapon.user or not self.weapon.user.isPlayer then return end

    self.dataContainer = self.gameObject.GetComponent(DataContainer)
    self.anchor = self:FindAnchor()
    self:ReadConfiguration()

    self.isMounted = false
    self.isOffsetApplied = false
    self.isLockOwned = false
    self.mountSince = nil
    self.lastAimTime = -math.huge
    self.lastSupportTime = -math.huge
    self.eyeOffset = Vector3.zero
    self.weaponOffset = Vector3.zero
    self.clearYaw = 0
    self.origAllowLean = Player.allowLean
    self.eyeRoot = PlayerCamera.fpCamera.transform.parent.parent
    self.actor = self.weapon.user

    if self.enableStationaryReload then
        self.script.AddValueMonitor("MonitorReloading", "OnReloadingChanged")
    end
    self:ApplyLegState(false)
end

function SimpleBipod:Update()
    if not self.actor then return end
    if self.isLockOwned and not self:CanLock() then
        self:Unlock()
    end
    if not self.anchor or not self.weapon.isUnholstered then return end

    local subWeapon = self.weapon.activeSubWeapon
    if subWeapon.isAiming or subWeapon.isReloading then
        self.lastAimTime = Time.time
    end
    if self.isMounted then
        if self:ShouldUnmount() then
            self:Unmount()
        end
    else
        self:UpdateMountEntry(subWeapon)
    end
end

function SimpleBipod:LateUpdate()
    if self.isMounted then
        self:UpdateOffset()
    elseif self.isOffsetApplied then
        self:ReleaseOffset()
    end
end

function SimpleBipod:OnEnable()
    if not self.actor then return end
    self:ApplyLegState(false)
end

function SimpleBipod:OnDisable()
    if not self.actor then return end
    self:Unlock()
    self:Unmount()
    if self.isOffsetApplied then
        self:ApplyOffset(Vector3.zero, Vector3.zero)
        self.isOffsetApplied = false
    end
    self.mountSince = nil
end

function SimpleBipod:FindAnchor()
    for _, child in ipairs(self.gameObject.GetComponentsInChildren(Transform)) do
        if child.gameObject.name == ANCHOR_NAME then return child end
    end
    return nil
end

function SimpleBipod:ReadConfiguration()
    self.raycastDistance = math.max(0, self:ReadFloat("raycastDistance", DEFAULT_RAYCAST_DISTANCE))
    self.detectionDelay = math.max(0, self:ReadFloat("detectionDelay", DEFAULT_DETECTION_DELAY))
    self.kickbackMultiplier = self:ReadFloat("bipodKickbackMultiplier", 1)
    self.snapMultiplier = self:ReadFloat("bipodSnapMultiplier", 1)
    self.spreadMultiplier = self:ReadFloat("bipodSpreadMultiplier", 1)
    self.yawLimit = math.max(0, self:ReadFloat("mountYawLimit", DEFAULT_YAW_LIMIT))
    self.pitchLimit = math.max(0, self:ReadFloat("mountPitchLimit", DEFAULT_PITCH_LIMIT))
    self.sensitivityMultiplier = math.max(0, self:ReadFloat("mountSensitivityMultiplier", 1))
    self.enableStationaryReload = self:ReadBool("enableStationaryReload")
    self.reloadStance = self:ReadBool("forceProneReload") and Stance.Prone or Stance.Crouch

    self.stateParameter = self:ReadParameter("stateParameterName")
    self.deployTrigger = self:ReadParameter("deployParameterName")
    self.undeployTrigger = self:ReadParameter("undeployParameterName")
    self.foldedState, self.deployedState = self:ReadStateValues()
end

function SimpleBipod:ReadStateValues()
    local text = ""
    if self.dataContainer and self.dataContainer.HasString("stateValues") then
        text = self.dataContainer.GetString("stateValues") or ""
    end
    local folded, deployed = text:match(STATE_VALUES_PATTERN)
    if not folded then return DEFAULT_FOLDED_STATE, DEFAULT_DEPLOYED_STATE end
    return tonumber(folded), tonumber(deployed)
end

function SimpleBipod:ReadParameter(id)
    if not self.weapon.animator or not self.dataContainer or not self.dataContainer.HasString(id) then return nil end
    local name = self.dataContainer.GetString(id)
    if not name or name == "" then return nil end
    return Animator.StringToHash(name)
end

function SimpleBipod:ReadFloat(id, default)
    if not self.dataContainer or not self.dataContainer.HasFloat(id) then return default end
    return self.dataContainer.GetFloat(id)
end

function SimpleBipod:ReadBool(id)
    if not self.dataContainer or not self.dataContainer.HasBool(id) then return false end
    return self.dataContainer.GetBool(id)
end

function SimpleBipod:UpdateMountEntry(subWeapon)
    local mountPoint = nil
    if subWeapon.isAiming and not subWeapon.isReloading and self:IsStationary() then
        mountPoint = self:FindMountPoint()
    end
    if not mountPoint then
        self.mountSince = nil
        return
    end
    self.mountSince = self.mountSince or Time.time
    if Time.time - self.mountSince >= self.detectionDelay then
        self:Mount(mountPoint)
    end
end

function SimpleBipod:ShouldUnmount()
    if Time.time - self.lastAimTime > AIM_GRACE then return true end
    if self:IsMoveInputHeld() then return true end
    if self.actor.isSeated or self.actor.isFallenOver then return true end

    local probeOrigin = self.mountPoint + Vector3.up * PROBE_LIFT
    if self:FindSupport(probeOrigin, self.raycastDistance + 2 * PROBE_LIFT) then
        self.lastSupportTime = Time.time
    end
    return Time.time - self.lastSupportTime > SUPPORT_GRACE
end

function SimpleBipod:FindMountPoint()
    local anchorPosition = self.anchor.position
    local hit = self:FindSupport(anchorPosition, self.raycastDistance)
    if not hit then return nil end

    local mountPoint = hit.point + Vector3.up * self.raycastDistance
    local eyePosition = PlayerCamera.fpCamera.transform.position
    if Physics.Linecast(eyePosition, mountPoint, RaycastTarget.Opaque) then return nil end
    if not self:IsEyeClear(eyePosition + mountPoint - anchorPosition) then return nil end
    return mountPoint
end

function SimpleBipod:FindSupport(origin, distance)
    local hit = Physics.Raycast(Ray(origin, Vector3.down), distance, RaycastTarget.ActorWalkable)
    if not hit or hit.normal.y < MIN_NORMAL_Y then return nil end
    return hit
end

function SimpleBipod:IsEyeClear(eyePosition)
    return not Physics.CheckSphere(eyePosition, EYE_RADIUS, RaycastTarget.Opaque)
end

function SimpleBipod:IsStationary()
    local velocity = self.actor.velocity
    return velocity.x * velocity.x + velocity.z * velocity.z <= MAX_SPEED * MAX_SPEED
end

function SimpleBipod:IsMoveInputHeld()
    if not Player.inputEnabled or not Player.movementInputEnabled then return false end
    return Input.GetKeyBindAxis(KeyBinds.Horizontal) ~= 0 or Input.GetKeyBindAxis(KeyBinds.Vertical) ~= 0
end

function SimpleBipod:GetPitch(direction)
    return HORIZON_ANGLE - Vector3.Angle(Vector3.up, direction)
end

function SimpleBipod:Mount(mountPoint)
    local baseEye = PlayerCamera.fpCamera.transform.parent.position
    local anchorRest = self.anchor.position - self.weaponOffset
    local weapon = self.weapon
    self.isMounted = true
    self.mountSince = nil
    self.mountPoint = mountPoint
    self.mountAnchorLocal = self.eyeRoot.InverseTransformDirection(anchorRest - baseEye)
    self.mountEyeHeight = baseEye.y
    self.mountForward = Vector3.ProjectOnPlane(self.eyeRoot.forward, Vector3.up)
    self.mountPitch = self:GetPitch(self.eyeRoot.forward)
    self.mountWeight = 0
    self.clearYaw = 0
    self.lastSupportTime = Time.time

    self.origBaseKickback = weapon.recoilBaseKickback
    self.origRandomKickback = weapon.recoilRandomKickback
    self.origSnapMagnitude = weapon.recoilSnapMagnitude
    self.origMaxSpreadAim = weapon.followupSpread.maxSpreadAim
    self.origMaxSpreadHip = weapon.followupSpread.maxSpreadHip
    self.sensitivityWeapon = weapon.activeSubWeapon
    self.origSensitivity = self.sensitivityWeapon.aimSensitivityMultiplier
    self:ApplyMount(true)
end

function SimpleBipod:Unmount()
    if not self.isMounted then return end
    self.isMounted = false
    self:ApplyMount(false)
    self.sensitivityWeapon = nil
end

function SimpleBipod:ApplyMount(isMounted)
    local weapon = self.weapon
    local kickback = isMounted and self.kickbackMultiplier or 1
    local spread = isMounted and self.spreadMultiplier or 1
    local sensitivity = isMounted and self.sensitivityMultiplier or 1
    local followupSpread = weapon.followupSpread
    if isMounted then
        self.origAllowLean = Player.allowLean
    end
    Player.allowLean = not isMounted and self.origAllowLean
    followupSpread.maxSpreadAim = self.origMaxSpreadAim * spread
    followupSpread.maxSpreadHip = self.origMaxSpreadHip * spread
    weapon.followupSpread = followupSpread
    weapon.recoilBaseKickback = self.origBaseKickback * kickback
    weapon.recoilRandomKickback = self.origRandomKickback * kickback
    weapon.recoilSnapMagnitude = self.origSnapMagnitude * (isMounted and self.snapMultiplier or 1)
    self.sensitivityWeapon.aimSensitivityMultiplier = self.origSensitivity * sensitivity
    self:ApplyLegState(isMounted)
    if isMounted then
        self:PlayHandAnimation(self.deployTrigger, self.undeployTrigger)
    else
        self:PlayHandAnimation(self.undeployTrigger, self.deployTrigger)
    end
end

function SimpleBipod:ApplyLegState(isDeployed)
    if not self.stateParameter then return end
    self.weapon.animator.SetInteger(self.stateParameter, isDeployed and self.deployedState or self.foldedState)
end

function SimpleBipod:PlayHandAnimation(trigger, pendingTrigger)
    local animator = self.weapon.animator
    if pendingTrigger then
        animator.ResetTrigger(pendingTrigger)
    end
    if trigger and self.gameObject.activeInHierarchy and not self.weapon.activeSubWeapon.isReloading then
        animator.SetTrigger(trigger)
    end
end

function SimpleBipod:UpdateOffset()
    if Player.actorIsGrounded then
        Player.MoveActor(self:GetBodyGap() + Vector3.down * GROUND_STICK)
    end
    local isBlocked = self:GetBodyGap().sqrMagnitude > SWING_TOLERANCE * SWING_TOLERANCE

    local baseEye = PlayerCamera.fpCamera.transform.parent.position
    local eyeTarget = self:GetEyeTarget()
    local hasEyeMoved = math.abs(baseEye.y - self.mountEyeHeight) > EYE_TOLERANCE
    if hasEyeMoved or not self:IsEyeClear(eyeTarget) then
        self:Unmount()
        return
    end

    self:ClampTraverse(isBlocked)
    self.mountWeight = MathUtils.Damp(self.mountWeight, 1, OFFSET_SMOOTHING, Time.deltaTime)
    self:ApplyOffset((eyeTarget - baseEye) * self.mountWeight, self:GetPinnedWeaponOffset() * self.mountWeight)
    self.isOffsetApplied = true
end

function SimpleBipod:GetEyeTarget()
    return self.mountPoint - self.eyeRoot.TransformDirection(self.mountAnchorLocal)
end

function SimpleBipod:GetBodyGap()
    return Vector3.ProjectOnPlane(self:GetEyeTarget() - self.eyeRoot.position, Vector3.up)
end

function SimpleBipod:GetPinnedWeaponOffset()
    local weaponParent = self.transform.parent
    if not weaponParent then return Vector3.zero end
    return self.mountPoint - self.anchor.position + self.transform.position - weaponParent.position
end

function SimpleBipod:ReleaseOffset()
    local eyeOffset = MathUtils.Damp(self.eyeOffset, Vector3.zero, OFFSET_SMOOTHING, Time.deltaTime)
    local weaponOffset = MathUtils.Damp(self.weaponOffset, Vector3.zero, OFFSET_SMOOTHING, Time.deltaTime)
    local isSettled = math.max(eyeOffset.sqrMagnitude, weaponOffset.sqrMagnitude) < OFFSET_SETTLED * OFFSET_SETTLED
    if isSettled then
        eyeOffset = Vector3.zero
        weaponOffset = Vector3.zero
    end
    self:ApplyOffset(eyeOffset, weaponOffset)
    self.isOffsetApplied = not isSettled
end

function SimpleBipod:ApplyOffset(eyeOffset, weaponOffset)
    local weaponParent = self.transform.parent
    self.eyeOffset = eyeOffset
    self.weaponOffset = weaponOffset
    PlayerCamera.fpCameraLocalPosition = PlayerCamera.fpCamera.transform.parent.InverseTransformVector(eyeOffset)
    if weaponParent then
        self.transform.localPosition = weaponParent.InverseTransformVector(weaponOffset)
    end
end

function SimpleBipod:ClampTraverse(isBlocked)
    if not Player.allowMouseLook then return end
    local forward = self.eyeRoot.forward
    local yaw = Vector3.SignedAngle(self.mountForward, Vector3.ProjectOnPlane(forward, Vector3.up), Vector3.up)
    local pitch = self:GetPitch(forward) - self.mountPitch
    if not isBlocked then
        self.clearYaw = Mathf.Clamp(yaw, -self.yawLimit, self.yawLimit)
    end
    local yawOvershoot = Mathf.DeltaAngle(self.clearYaw, yaw)
    local pitchOvershoot = pitch - Mathf.Clamp(pitch, -self.pitchLimit, self.pitchLimit)
    if yawOvershoot ~= 0 or pitchOvershoot ~= 0 then
        PlayerCamera.RotateFirstPersonCamera(Vector2(-yawOvershoot, -pitchOvershoot))
    end
end

function SimpleBipod:MonitorReloading()
    if self.actor.isDead then return nil end
    return self.weapon.activeSubWeapon.isReloading
end

function SimpleBipod:OnReloadingChanged(isReloading)
    if isReloading and self:CanLock() then
        self:Lock()
    else
        self:Unlock()
    end
end

function SimpleBipod:CanLock()
    local actor = self.actor
    if actor.isDead or actor.isSeated or actor.isOnLadder then return false end
    return not actor.isSwimming and not actor.isFallenOver and not actor.isParachuteDeployed
end

function SimpleBipod:Lock()
    if self.isLockOwned then return end
    self.origAllowChangeStance = Player.allowChangeStance
    self.origMovementInputEnabled = Player.movementInputEnabled
    self.isLockOwned = true
    if not self.isMounted and STANCE_RANK[self.actor.stance] < STANCE_RANK[self.reloadStance] then
        self.actor.ForceStance(self.reloadStance)
    end
    Player.allowChangeStance = false
    Player.movementInputEnabled = false
end

function SimpleBipod:Unlock()
    if not self.isLockOwned then return end
    Player.allowChangeStance = self.origAllowChangeStance
    Player.movementInputEnabled = self.origMovementInputEnabled
    self.isLockOwned = false
end
