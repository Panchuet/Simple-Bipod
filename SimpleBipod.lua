behaviour("SimpleBipod")

-- Keys:
--   raycastDistance            (float)  : Leg length in meters, from BipodObject down to the feet (default 0.5)
--   detectionDelay             (float)  : Seconds to aim, stand still and have a surface under the legs before deploying (default 0.2)
--   bipodKickbackMultiplier    (float)  : Multiplier applied to recoilBaseKickback and recoilRandomKickback while deployed (default 1)
--   bipodSnapMultiplier        (float)  : Multiplier applied to recoilSnapMagnitude while deployed (default 1)
--   bipodSpreadMultiplier      (float)  : Multiplier applied to followupSpread maxSpreadAim and maxSpreadHip while deployed (default 1)
--   mountYawLimit              (float)  : Degrees the player can turn left or right while deployed, 180 is a full circle (default 180)
--   mountPitchLimit            (float)  : Degrees the player can look up or down while deployed (default 20)
--   mountSensitivityMultiplier (float)  : Multiplier applied to aim sensitivity while deployed (default 1)
--   enableStationaryReload     (bool)   : If true, a reload forces a crouch and roots the player until it ends
--   forceProneReload           (bool)   : If true, the stationary reload goes prone instead of crouched
--   deployParameterName        (string) : Name of the animator trigger parameter for the deploy hand animation
--   undeployParameterName      (string) : Name of the animator trigger parameter for the fold hand animation
--   stateParameterName         (string) : Name of the animator int parameter (holds the physical bipod position)
--   stateValues                (string) : Two space-separated ints e.g. "0 1" (0 = folded, 1 = deployed, default "0 1")

function SimpleBipod:Start()
    self.weapon = self.gameObject.GetComponent(Weapon)
    if not self.weapon or not self.weapon.user or not self.weapon.user.isPlayer then return end

    self.dataContainer = self.gameObject.GetComponent(DataContainer)
    self.anchor = self:FindAnchor()
    self:ReadConfiguration()

    self.isMounted = false
    self.isLockOwned = false
    self.mountSince = nil
    self.lastAimTime = -math.huge
    self.offsetWeight = 0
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
    if not self.actor then return end
    if self.isMounted then
        self:UpdateOffset()
    elseif self.offsetWeight > 0 then
        self:BlendOffset(0)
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
    if self.offsetWeight > 0 then
        self.offsetWeight = 0
        self:ApplyOffset(Vector3.zero, Vector3.zero)
    end
    self.mountSince = nil
end

function SimpleBipod:FindAnchor()
    for _, child in ipairs(self.gameObject.GetComponentsInChildren(Transform)) do
        if child.gameObject.name == "BipodObject" then return child end
    end
    return nil
end

function SimpleBipod:ReadConfiguration()
    self.raycastDistance = math.max(0, self:ReadFloat("raycastDistance", 0.5))
    self.detectionDelay = math.max(0, self:ReadFloat("detectionDelay", 0.2))
    self.kickbackMultiplier = self:ReadFloat("bipodKickbackMultiplier", 1)
    self.snapMultiplier = self:ReadFloat("bipodSnapMultiplier", 1)
    self.spreadMultiplier = self:ReadFloat("bipodSpreadMultiplier", 1)
    self.yawLimit = math.max(0, self:ReadFloat("mountYawLimit", 180))
    self.pitchLimit = math.max(0, self:ReadFloat("mountPitchLimit", 20))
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
    local folded, deployed = text:match("^%s*(-?%d+)%s+(-?%d+)%s*$")
    if not folded then return 0, 1 end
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
    if Time.time - self.lastAimTime > 0.3 then return true end
    if self:IsMoveInputHeld() then return true end
    if self.actor.isSeated or self.actor.isFallenOver then return true end

    local probe = Ray(self.mountPoint, Vector3.down)
    return not Physics.Raycast(probe, 2 * self.raycastDistance, RaycastTarget.ActorWalkable)
end

function SimpleBipod:FindMountPoint()
    local anchorPosition = self.anchor.position
    local hit = Physics.Raycast(Ray(anchorPosition, Vector3.down), self.raycastDistance, RaycastTarget.ActorWalkable)
    if not hit then return nil end

    local mountPoint = hit.point + Vector3.up * self.raycastDistance
    local eyePosition = PlayerCamera.fpCamera.transform.position
    if Physics.Linecast(eyePosition, mountPoint, RaycastTarget.Opaque) then return nil end
    if not self:IsEyeClear(eyePosition + mountPoint - anchorPosition) then return nil end
    return mountPoint
end

function SimpleBipod:IsEyeClear(eyePosition)
    return not Physics.CheckSphere(eyePosition, 0.1, RaycastTarget.Opaque)
end

function SimpleBipod:IsStationary()
    return Vector3.ProjectOnPlane(self.actor.velocity, Vector3.up).magnitude <= 0.5
end

function SimpleBipod:IsMoveInputHeld()
    if not Player.inputEnabled or not Player.movementInputEnabled then return false end
    return Input.GetKeyBindAxis(KeyBinds.Horizontal) ~= 0 or Input.GetKeyBindAxis(KeyBinds.Vertical) ~= 0
end

function SimpleBipod:Mount(mountPoint)
    local baseEye = PlayerCamera.fpCamera.transform.parent.position
    local anchorRest = self.anchor.position - self.weaponOffset * self.offsetWeight
    local weapon = self.weapon
    self.isMounted = true
    self.mountSince = nil
    self.mountPoint = mountPoint
    self.mountAnchorLocal = self.eyeRoot.InverseTransformDirection(anchorRest - baseEye)
    self.mountEyeHeight = baseEye.y
    self.mountForward = Vector3.ProjectOnPlane(self.eyeRoot.forward, Vector3.up)
    self.mountUpAngle = Vector3.Angle(Vector3.up, self.eyeRoot.forward)
    self.clearYaw = 0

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
        Player.MoveActor(self:GetBodyGap() + Vector3.down * 0.05)
    end
    local isBlocked = self:GetBodyGap().magnitude > 0.05

    local baseEye = PlayerCamera.fpCamera.transform.parent.position
    local eyeTarget = self:GetEyeTarget()
    if math.abs(baseEye.y - self.mountEyeHeight) > 0.3 or not self:IsEyeClear(eyeTarget) then
        self:Unmount()
        return
    end

    self:ClampTraverse(isBlocked)
    self.eyeOffset = eyeTarget - baseEye
    self.weaponOffset = self:GetPinnedWeaponOffset()
    self:BlendOffset(1)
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

function SimpleBipod:BlendOffset(targetWeight)
    self.offsetWeight = Mathf.MoveTowards(self.offsetWeight, targetWeight, Time.deltaTime / 0.15)
    self:ApplyOffset(self.eyeOffset * self.offsetWeight, self.weaponOffset * self.offsetWeight)
end

function SimpleBipod:ApplyOffset(eyeOffset, weaponOffset)
    local weaponParent = self.transform.parent
    PlayerCamera.fpCameraLocalPosition = PlayerCamera.fpCamera.transform.parent.InverseTransformVector(eyeOffset)
    if weaponParent then
        self.transform.localPosition = weaponParent.InverseTransformVector(weaponOffset)
    end
end

function SimpleBipod:ClampTraverse(isBlocked)
    if not Player.allowMouseLook then return end
    local forward = self.eyeRoot.forward
    local yaw = Vector3.SignedAngle(self.mountForward, Vector3.ProjectOnPlane(forward, Vector3.up), Vector3.up)
    local pitch = self.mountUpAngle - Vector3.Angle(Vector3.up, forward)
    if not isBlocked then
        self.clearYaw = Mathf.Clamp(yaw, -self.yawLimit, self.yawLimit)
    end
    local yawOvershoot = Mathf.DeltaAngle(self.clearYaw, yaw)
    local pitchOvershoot = pitch - Mathf.Clamp(pitch, -self.pitchLimit, self.pitchLimit)
    if yawOvershoot ~= 0 or pitchOvershoot ~= 0 then
        PlayerCamera.RotateFirstPersonCamera(Vector2(-yawOvershoot, -pitchOvershoot))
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
    local stance = self.actor.stance
    if not self.isMounted and stance ~= Stance.Prone and stance ~= self.reloadStance then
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
