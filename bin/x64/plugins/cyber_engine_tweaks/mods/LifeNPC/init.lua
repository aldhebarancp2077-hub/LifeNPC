local MOD_NAME = "LifeNPC"
local MOD_VERSION = "1.0.5"
local CONFIG_PATH = "config.json"

local DEFAULTS = {
    language = 1,
    enabled = true,
    pauseInScenes = true,
    physicalCollision = true,
    bodyResistance = true,
    targetMode = 1,
    maxDistance = 2,
    headLookAt = true,
    greetingChance = 4,
    nightCityBanterChance = 3,
    fearTurnChance = 2,
    stepAsideChance = 2,
    bumpKnockdownChance = 3,
}

local config = {
    language = DEFAULTS.language,
    enabled = DEFAULTS.enabled,
    pauseInScenes = DEFAULTS.pauseInScenes,
    physicalCollision = DEFAULTS.physicalCollision,
    bodyResistance = DEFAULTS.bodyResistance,
    targetMode = DEFAULTS.targetMode,
    maxDistance = DEFAULTS.maxDistance,
    headLookAt = DEFAULTS.headLookAt,
    greetingChance = DEFAULTS.greetingChance,
    nightCityBanterChance = DEFAULTS.nightCityBanterChance,
    fearTurnChance = DEFAULTS.fearTurnChance,
    stepAsideChance = DEFAULTS.stepAsideChance,
    bumpKnockdownChance = DEFAULTS.bumpKnockdownChance,
}

local reactionTimer = 0
local collisionTimer = 0
local reactedNPCs = {}
local bumpedNPCs = {}
local activeLookAts = {}
local knockdownClearTime = 0
local spawnGraceTimer = 0
local camLookLowEvent = nil
local camLookHighEvent = nil
local camLookAppliedTarget = nil

local function log(message)
    print("[" .. MOD_NAME .. "] " .. message)
end

local function saveConfig()
    local encodedOk, encoded = pcall(json.encode, config)
    if not encodedOk or type(encoded) ~= "string" then return end
    local file = io.open(CONFIG_PATH, "w")
    if file then
        file:write(encoded)
        file:close()
    end
end

local function loadConfig()
    local file = io.open(CONFIG_PATH, "r")
    if not file then
        saveConfig()
        return
    end
    local contents = file:read("*a")
    file:close()
    local decodedOk, data = pcall(json.decode, contents)
    if decodedOk and type(data) == "table" then
        for k, v in pairs(DEFAULTS) do
            if type(data[k]) == type(v) then
                config[k] = data[k]
            end
        end
    end
end

local function isActorInCustomSceneOrWorkspot(actor)
    if not actor then return false end
    local ok, inWorkspot = pcall(function()
        local ws = Game.GetWorkspotSystem()
        return ws and ws:IsActorInWorkspot(actor)
    end)
    if ok and inWorkspot then
        return true
    end
    return false
end

local function isPlayerCarryingBody(player)
    if not player then return false end

    local okSE, hasCarrySE = pcall(function()
        local se = Game.GetStatusEffectSystem()
        if not se then return false end
        return se:HasStatusEffect(player:GetEntityID(), TweakDBID.new("GameplayRestriction.BodyCarrying"))
    end)
    if okSE and hasCarrySE then return true end

    local okBB, busyTakedown = pcall(function()
        local bbDefs = Game.GetAllBlackboardDefs()
        local bb = Game.GetBlackboardSystem():GetLocalInstanced(player:GetEntityID(), bbDefs.PlayerStateMachine)
        if not bb then return false end
        if bb:GetBool(bbDefs.PlayerStateMachine.Carrying) then return true end
        local tdState = bb:GetInt(bbDefs.PlayerStateMachine.TakeDown)
        return type(tdState) == "number" and tdState > 0
    end)
    return okBB and busyTakedown == true
end

local function isPlayerBusyInScene(player)
    if not player then return false end

    if isPlayerCarryingBody(player) then
        return true
    end

    if not config.pauseInScenes then return false end

    if isActorInCustomSceneOrWorkspot(player) then
        return true
    end

    local okTier, tier = pcall(function()
        local bbDefs = Game.GetAllBlackboardDefs()
        local bb = Game.GetBlackboardSystem():GetLocalInstanced(player:GetEntityID(), bbDefs.PlayerStateMachine)
        return bb and bb:GetInt(bbDefs.PlayerStateMachine.SceneTier) or 1
    end)
    if okTier and type(tier) == "number" and tier >= 3 then
        return true
    end

    local okAMM, ammBusy = pcall(function()
        local amm = GetMod("AppearanceMenuMod")
        if not amm then return false end
        if amm.Poses and amm.Poses.activePose then return true end
        if amm.Director and amm.Director.activeScript then return true end
        return false
    end)
    if okAMM and ammBusy then
        return true
    end

    return false
end

local function isEligibleForReactions(npc)
    if not npc or not npc:IsNPC() or npc:IsDead() then return false end

    local okState, invalidState = pcall(function()
        if npc:IsDefeated() or npc:IsUnconscious() then return true end
        if Game.GetMountingFacility():IsMountedToAnything(npc) then return true end
        return false
    end)
    if okState and invalidState then return false end

    if npc:IsQuest() then return false end

    local okDialogue, inDialogue = pcall(function() return npc:IsInDialogue() end)
    if okDialogue and inDialogue then return false end

    if isActorInCustomSceneOrWorkspot(npc) then
        return false
    end

    if config.targetMode == 1 then
        return npc:IsCrowd()
    end
    return true
end

local function sendLookAtEvents(npc, player)
    if not npc or not player then return end

    local lookAtHead = LookAtAddEvent.new()
    lookAtHead.bodyPart = CName.new("Head")
    lookAtHead:SetEntityTarget(player, CName.new("Head"), Vector4.new(0, 0, 0, 1))
    lookAtHead.request.transitionSpeed = 90.0
    lookAtHead.request.hasOutTransition = true
    lookAtHead.request.outTransitionSpeed = 50.0
    lookAtHead.request.limits.softLimitDegrees = 85.0
    lookAtHead.request.limits.hardLimitDegrees = 110.0
    lookAtHead.request.limits.hardLimitDistance = 12.0
    lookAtHead.request.limits.backLimitDegrees = 95.0
    lookAtHead.request.calculatePositionInParentSpace = false
    npc:QueueEvent(lookAtHead)

    local lookAtEyes = LookAtAddEvent.new()
    lookAtEyes.bodyPart = CName.new("Eyes")
    lookAtEyes:SetEntityTarget(player, CName.new("Head"), Vector4.new(0, 0, 0, 1))
    lookAtEyes.request.transitionSpeed = 140.0
    lookAtEyes.request.hasOutTransition = true
    lookAtEyes.request.outTransitionSpeed = 80.0
    lookAtEyes.request.limits.softLimitDegrees = 95.0
    lookAtEyes.request.limits.hardLimitDegrees = 120.0
    lookAtEyes.request.limits.hardLimitDistance = 12.0
    lookAtEyes.request.limits.backLimitDegrees = 100.0
    lookAtEyes.request.calculatePositionInParentSpace = false
    npc:QueueEvent(lookAtEyes)
end

local function makeNPCLookAtPlayer(npc, player)
    if not config.headLookAt or not npc or not player then return end
    local id = tostring(npc:GetEntityID().hash)
    activeLookAts[id] = {
        entity = npc,
        untilTime = os.clock() + 3.5
    }
    sendLookAtEvents(npc, player)
end

local function sendStim(npc, player, stimType)
    local stimComp = npc:GetStimBroadcasterComponent()
    if stimComp then
        stimComp:TriggerSingleBroadcast(npc, stimType)
    end
    local broadcaster = player:GetStimBroadcasterComponent()
    if broadcaster then
        broadcaster:SendDrirectStimuliToTarget(player, stimType, npc)
    end
end

local function moveNPCToOffset(npc, targetPos, speedType)
    local aiComp = npc:GetAIControllerComponent()
    if not aiComp then return end

    local wp = WorldPosition.new()
    WorldPosition.SetVector4(wp, targetPos)

    local moveCmd = AIMoveToCommand.new()
    local posSpec = AIPositionSpec.new()
    posSpec:SetWorldPosition(wp)
    moveCmd.movementTarget = posSpec
    moveCmd.movementType = speedType
    moveCmd.desiredDistanceFromTarget = 1.0
    moveCmd.finishWhenDestinationReached = true
    aiComp:SendCommand(moveCmd)
end

local function triggerKnockdownAndInsult(npc, player)
    makeNPCLookAtPlayer(npc, player)

    local isSprinting = false
    pcall(function()
        isSprinting = player:IsSprinting()
    end)

    if isSprinting or math.random(1, 2) == 1 then
        GameObject.PlayVoiceOver(npc, CName.new("fear_flee"), CName.new("Scripts:LifeNPC"))
        local nPos = npc:GetWorldPosition()
        local pPos = player:GetWorldPosition()
        local dx = nPos.x - pPos.x
        local dy = nPos.y - pPos.y
        local dist = math.sqrt(dx * dx + dy * dy)
        if dist > 0.01 then
            local pushPos = Vector4.new(nPos.x + (dx / dist) * 1.4, nPos.y + (dy / dist) * 1.4, nPos.z, 1.0)
            Game.GetTeleportationFacility():Teleport(npc, pushPos, npc:GetWorldOrientation():ToEulerAngles())
        end
    else
        GameObject.PlayVoiceOver(npc, CName.new("warning"), CName.new("Scripts:LifeNPC"))
        local seSystem = Game.GetStatusEffectSystem()
        if seSystem then
            seSystem:ApplyStatusEffect(player:GetEntityID(), "BaseStatusEffect.Knockdown")
            knockdownClearTime = os.clock() + 1.6
        end
    end
end

local function applyCollisionBarrier(player)
    if not config.physicalCollision or not player then return end

    local searchQuery = Game["TSQ_ALL;"]()
    searchQuery.maxDistance = 4.0
    local success, targets = Game.GetTargetingSystem():GetTargetParts(player, searchQuery)
    if not success or not targets then return end

    local now = os.clock()
    local pPos = player:GetWorldPosition()
    local validNPCs = {}
    local minPlayerDist = 0.85
    local minNpcDist = 0.55

    for _, part in ipairs(targets) do
        local ent = part:GetComponent():GetEntity()
        if isEligibleForReactions(ent) then
            table.insert(validNPCs, ent)
        end
    end

    for _, npc in ipairs(validNPCs) do
        local id = tostring(npc:GetEntityID().hash)
        local nPos = npc:GetWorldPosition()
        local dx = nPos.x - pPos.x
        local dy = nPos.y - pPos.y
        local dz = math.abs(nPos.z - pPos.z)
        local dist = math.sqrt(dx * dx + dy * dy)

        if dz < 1.2 and dist > 0.01 and dist < minPlayerDist then
            local push = (minPlayerDist - dist)
            local nx = dx / dist
            local ny = dy / dist
            local newPos = Vector4.new(nPos.x + nx * push, nPos.y + ny * push, nPos.z, 1.0)
            Game.GetTeleportationFacility():Teleport(npc, newPos, npc:GetWorldOrientation():ToEulerAngles())

            if not bumpedNPCs[id] or (now - bumpedNPCs[id]) > 8.0 then
                bumpedNPCs[id] = now
                local chance = config.bumpKnockdownChance
                if config.bodyResistance and chance > 0 then
                    local statsSystem = Game.GetStatsSystem()
                    if statsSystem then
                        local bodyLevel = statsSystem:GetStatValue(player:GetEntityID(), gamedataStatType.Strength) or 3
                        local factor = 1.0 - (math.max(0, math.min(bodyLevel - 3, 17)) / 17.0) * 0.5
                        chance = chance * factor
                    end
                end
                if chance > 0 and (math.random() * 10.0) <= chance then
                    triggerKnockdownAndInsult(npc, player)
                end
            end
        end
    end


    for i = 1, #validNPCs do
        for j = i + 1, #validNPCs do
            local npcA = validNPCs[i]
            local npcB = validNPCs[j]
            local posA = npcA:GetWorldPosition()
            local posB = npcB:GetWorldPosition()
            local dx = posB.x - posA.x
            local dy = posB.y - posA.y
            local dz = math.abs(posB.z - posA.z)
            local dist = math.sqrt(dx * dx + dy * dy)

            if dz < 1.2 and dist > 0.01 and dist < minNpcDist then
                local push = (minNpcDist - dist) * 0.5
                local nx = dx / dist
                local ny = dy / dist
                Game.GetTeleportationFacility():Teleport(npcA, Vector4.new(posA.x - nx * push, posA.y - ny * push, posA.z, 1.0), npcA:GetWorldOrientation():ToEulerAngles())
                Game.GetTeleportationFacility():Teleport(npcB, Vector4.new(posB.x + nx * push, posB.y + ny * push, posB.z, 1.0), npcB:GetWorldOrientation():ToEulerAngles())
            end

        end
    end
end

local function reactGreeting(npc, player)
    makeNPCLookAtPlayer(npc, player)
    GameObject.PlayVoiceOver(npc, CName.new("greeting"), CName.new("Scripts:LifeNPC"))
end

local function reactNightCityBanter(npc, player)
    makeNPCLookAtPlayer(npc, player)
    local voTag = (math.random(1, 2) == 1) and "compliment" or "warning"
    GameObject.PlayVoiceOver(npc, CName.new(voTag), CName.new("Scripts:LifeNPC"))
end

local function reactFearAndTurnAway(npc, player)
    makeNPCLookAtPlayer(npc, player)
    GameObject.PlayVoiceOver(npc, CName.new("fear_flee"), CName.new("Scripts:LifeNPC"))
    sendStim(npc, player, gamedataStimType.Terror)

    local npcPos = npc:GetWorldPosition()
    local playerPos = player:GetWorldPosition()
    local dirX = npcPos.x - playerPos.x
    local dirY = npcPos.y - playerPos.y
    local len = math.sqrt(dirX * dirX + dirY * dirY)
    if len > 0.01 then
        dirX = dirX / len
        dirY = dirY / len
    end

    local retreatPos = Vector4.new(npcPos.x + dirX * 5.0, npcPos.y + dirY * 5.0, npcPos.z, 1.0)
    moveNPCToOffset(npc, retreatPos, moveMovementType.Sprint)
end

local function reactStepAsideFear(npc, player)
    makeNPCLookAtPlayer(npc, player)
    GameObject.PlayVoiceOver(npc, CName.new("fear_beg"), CName.new("Scripts:LifeNPC"))

    local npcPos = npc:GetWorldPosition()
    local playerForward = player:GetWorldForward()
    local side = (math.random(1, 2) == 1) and 1.0 or -1.0
    local sideX = -playerForward.y * side
    local sideY = playerForward.x * side

    local asidePos = Vector4.new(npcPos.x + sideX * 2.0, npcPos.y + sideY * 2.0, npcPos.z, 1.0)
    moveNPCToOffset(npc, asidePos, moveMovementType.Walk)
end

local LANG_NAMES = {
    "English", "Espanol", "Portugues (BR)", "Francais", "Deutsch",
    "Italiano", "Polski", "Русский", "Українська", "Cestina",
    "Magyar", "Turkce", "简体中文", "繁體中文", "日本語", "한국어", "Hindi"
}

local LOCALES = {
    [1] = { -- English
        subGen = "General & Collisions",
        enTitle = "Enable LifeNPC", enDesc = "Enables or disables dynamic reactions from nearby NPCs.",
        pauseTitle = "Pause during poses & scenes", pauseDesc = "Automatically pauses NPC voices and collisions during AMM/OpenSex poses, workspots, and cutscenes.",
        tgtTitle = "Affected NPCs", tgtDesc = "Choose whether reactions apply only to pedestrians or all non-quest NPCs.",
        tgtOpts = { "Pedestrians only (Crowd)", "All NPCs (non-quest)" },
        colTitle = "Physical collision barrier", colDesc = "Enables physical collision between V and NPCs (required for bumps).",
        lookTitle = "Head and eye look-at towards V", lookDesc = "Makes NPCs turn their head and eyes towards V when reacting.",
        distTitle = "Detection distance (meters)", distDesc = "Maximum distance to trigger greetings and reactions when passing by (1m to 10m).",
        subRea = "Proximity & Bump Reactions (0-10)",
        r0Title = "0. Friendly greeting (Proximity)", r0Desc = "NPCs look at V and greet politely when passing close by.",
        r1Title = "1. Fear and quick turn-away", r1Desc = "The NPC reacts with fear, turns around, and moves away 5 meters quickly.",
        r2Title = "2. Step aside in fear", r2Desc = "The NPC nervously steps 2 meters aside to let V pass.",
        r3Title = "3. On bump: Knockdown and insult", r3Desc = "Direct chance (0-10) for V to get knocked down with an insult upon bumping.",
        r4Title = "4. Night City street attitude (Proximity)", r4Desc = "NPCs look at V and drop sarcastic, gritty, or provocative Night City street remarks.",
        bodyTitle = "Body attribute resistance (Max -50%)", bodyDesc = "V's Body attribute reduces bump knockdown chance by up to 50% at Body 20."
    },
    [2] = { -- Espanol
        subGen = "General y Colisiones",
        enTitle = "Activar LifeNPC", enDesc = "Activa o desactiva las reacciones dinamicas de los NPCs cercanos.",
        pauseTitle = "Pausar en poses y escenas", pauseDesc = "Pausa automaticamente voces y colisiones de NPCs durante poses de AMM/OpenSex, workspots y escenas.",
        tgtTitle = "NPCs afectados", tgtDesc = "Elige si las reacciones aplican solo a peatones o a todos los NPCs (sin misiones).",
        tgtOpts = { "Solo peatones (Crowd)", "Todos los NPCs (sin misiones)" },
        colTitle = "Barrera fisica de choque", colDesc = "Activa la colision fisica entre V y los NPCs (necesaria para choques).",
        lookTitle = "Mirada de cabeza y ojos hacia V", lookDesc = "Hace que los NPCs giren la cabeza y los ojos hacia V al reaccionar.",
        distTitle = "Distancia de deteccion (metros)", distDesc = "Distancia maxima para activar saludos y reacciones al pasar cerca (1m a 10m).",
        subRea = "Reacciones de Proximidad y Choque (0-10)",
        r0Title = "0. Saludo cordial (Proximidad)", r0Desc = "Los NPCs miran a V y saludan amablemente al pasar cerca.",
        r1Title = "1. Miedo y darse vuelta rapido", r1Desc = "El NPC reacciona con miedo, da media vuelta y se aleja 5 metros rapido.",
        r2Title = "2. Ceder el paso con miedo", r2Desc = "El NPC se hace 2 metros a un costado con nervios para dejar pasar a V.",
        r3Title = "3. Al chocar: Caida al suelo e insulto", r3Desc = "Probabilidad directa (0-10) de que V caiga al suelo con un insulto al chocar.",
        r4Title = "4. Comentario acido / callejero de Night City", r4Desc = "Los NPCs miran a V y sueltan frases sarcasticas, crudas o provocadoras al estilo Night City.",
        bodyTitle = "Resistencia por Constitucion (Max -50%)", bodyDesc = "El atributo Constitucion de V reduce la probabilidad de caida al chocar hasta un 50% en nivel 20."
    },
    [3] = { -- Portugues BR
        subGen = "Geral e Colisoes",
        enTitle = "Ativar LifeNPC", enDesc = "Ativa ou desativa as reacoes dinamicas dos NPCs proximos.",
        pauseTitle = "Pausar em poses e cenas", pauseDesc = "Pausa automaticamente vozes e colisoes de NPCs durante poses do AMM/OpenSex, workspots e cenas.",
        tgtTitle = "NPCs afetados", tgtDesc = "Escolha se as reacoes se aplicam apenas a pedestres ou a todos os NPCs (sem missoes).",
        tgtOpts = { "Apenas pedestres (Crowd)", "Todos os NPCs (sem missoes)" },
        colTitle = "Barreira fisica de colisao", colDesc = "Ativa a colisao fisica entre V e os NPCs (necessaria para esbarroes).",
        lookTitle = "Olhar de cabeca e olhos para V", lookDesc = "Faz os NPCs virarem a cabeca e os olhos para V ao reagir.",
        distTitle = "Distancia de deteccao (metros)", distDesc = "Distancia maxima para ativar saudacoes e reacoes ao passar perto (1m a 10m).",
        subRea = "Reacoes de Proximidade e Esbarrao (0-10)",
        r0Title = "0. Saudacao cordial (Proximidade)", r0Desc = "Os NPCs olham para V e cumprimentam educadamente ao passar perto.",
        r1Title = "1. Medo e virar-se rapido", r1Desc = "O NPC reage com medo, da meia-volta e se afasta 5 metros rapidamente.",
        r2Title = "2. Dar passagem com medo", r2Desc = "O NPC se afasta 2 metros para o lado com nervosismo para deixar V passar.",
        r3Title = "3. Ao esbarrar: Queda no chao e insulto", r3Desc = "Chance direta (0-10) de V cair no chao com um insulto ao esbarrar.",
        r4Title = "4. Atitude acida de Night City (Proximidade)", r4Desc = "Os NPCs olham para V e soltam comentarios sarcasticos ou provocadores tipicos de Night City.",
        bodyTitle = "Resistencia por Constituicao (Max -50%)", bodyDesc = "O atributo Constituicao de V reduz a chance de queda ao esbarrar em ate 50% no nivel 20."
    },
    [4] = { -- Francais
        subGen = "General et Collisions",
        enTitle = "Activer LifeNPC", enDesc = "Active ou desactive les reactions dynamiques des PNJ proches.",
        pauseTitle = "Pause pendant les poses et scenes", pauseDesc = "Met en pause les voix et collisions des PNJ pendant les poses AMM/OpenSex, workspots et scenes.",
        tgtTitle = "PNJ concernes", tgtDesc = "Choisissez si les reactions s'appliquent aux pietons ou a tous les PNJ (hors quetes).",
        tgtOpts = { "Pietons uniquement (Crowd)", "Tous les PNJ (hors quetes)" },
        colTitle = "Barriere physique de collision", colDesc = "Active la collision physique entre V et les PNJ (requise pour les bousculades).",
        lookTitle = "Regard tete et yeux vers V", lookDesc = "Fait tourner la tete et les yeux des PNJ vers V lorsqu'ils reagissent.",
        distTitle = "Distance de detection (metres)", distDesc = "Distance maximale pour declencher les salutations et reactions (1m a 10m).",
        subRea = "Reactions de Proximite et Bousculade (0-10)",
        r0Title = "0. Salutation cordiale (Proximite)", r0Desc = "Les PNJ regardent V et saluent poliment en passant a proximite.",
        r1Title = "1. Peur et demi-tour rapide", r1Desc = "Le PNJ reagit avec peur, fait demi-tour et s'eloigne rapidement de 5 metres.",
        r2Title = "2. Ceder le passage avec peur", r2Desc = "Le PNJ s'ecarte nerveusement de 2 metres sur le cote pour laisser passer V.",
        r3Title = "3. En cas de choc : Chute au sol et insulte", r3Desc = "Probabilite directe (0-10) que V tombe au sol avec une insulte lors d'un choc.",
        r4Title = "4. Attitude acide de Night City (Proximite)", r4Desc = "Les PNJ regardent V et lancent des remarques sarcastiques ou provocantes typiques de Night City.",
        bodyTitle = "Resistance via Constitution (Max -50%)", bodyDesc = "L'attribut Constitution de V reduit le risque de chute lors d'un choc jusqu'a 50% au niveau 20."
    },
    [5] = { -- Deutsch
        subGen = "Allgemein und Kollisionen",
        enTitle = "LifeNPC aktivieren", enDesc = "Aktiviert oder deaktiviert dynamische Reaktionen nahegelegener NPCs.",
        pauseTitle = "Pause bei Posen und Szenen", pauseDesc = "Pausiert NPC-Stimmen und Kollisionen automatisch waehrend AMM/OpenSex-Posen und Workspots.",
        tgtTitle = "Betroffene NPCs", tgtDesc = "Waehle, ob Reaktionen nur fuer Fussgaenger oder alle Nicht-Quest-NPCs gelten.",
        tgtOpts = { "Nur Fussgaenger (Crowd)", "Alle NPCs (ohne Quests)" },
        colTitle = "Physische Kollisionsbarriere", colDesc = "Aktiviert physische Kollision zwischen V und NPCs (fuer Zusammenstoesse erforderlich).",
        lookTitle = "Kopf- und Augenblick zu V", lookDesc = "Laesst NPCs beim Reagieren Kopf und Augen zu V drehen.",
        distTitle = "Erkennungsdistanz (Meter)", distDesc = "Maximale Distanz zum Ausloesen von Gruessen und Reaktionen (1m bis 10m).",
        subRea = "Naehe- und Kollisionsreaktionen (0-10)",
        r0Title = "0. Freundlicher Gruss (Naehe)", r0Desc = "NPCs schauen V an und gruessen hoeflich beim Vorbeigehen.",
        r1Title = "1. Angst und schnelles Wegdrehen", r1Desc = "Der NPC reagiert aengstlich, dreht um und entfernt sich schnell 5 Meter.",
        r2Title = "2. Aengstlich Platz machen", r2Desc = "Der NPC tritt nervoes 2 Meter zur Seite, um V vorbeizulassen.",
        r3Title = "3. Bei Zusammenstoss: Sturz und Beleidigung", r3Desc = "Direkte Chance (0-10), dass V bei einem Zusammenstoss mit Beleidigung stuerzt.",
        r4Title = "4. Bissige Night-City-Sprueche (Naehe)", r4Desc = "NPCs schauen V an und machen sarkastische oder provozierende Night-City-Bemerkungen.",
        bodyTitle = "Konstitutions-Widerstand (Max. -50%)", bodyDesc = "Vs Konstitutions-Attribut verringert die Sturzchance bei Zusammenstoessen um bis zu 50% auf Stufe 20."
    },
    [6] = { -- Italiano
        subGen = "Generale e Collisioni",
        enTitle = "Attiva LifeNPC", enDesc = "Attiva o disattiva le reazioni dinamiche degli NPC vicini.",
        pauseTitle = "Pausa durante pose e scene", pauseDesc = "Mette in pausa voci e collisioni degli NPC durante pose AMM/OpenSex, workspot e scene.",
        tgtTitle = "NPC interessati", tgtDesc = "Scegli se le reazioni si applicano solo ai pedoni o a tutti gli NPC (senza missioni).",
        tgtOpts = { "Solo pedoni (Crowd)", "Tutti gli NPC (senza missioni)" },
        colTitle = "Barriera fisica di collisione", colDesc = "Attiva la collisione fisica tra V e gli NPC (necessaria per gli urti).",
        lookTitle = "Sguardo di testa e occhi verso V", lookDesc = "Fa girare la testa e gli occhi degli NPC verso V quando reagiscono.",
        distTitle = "Distanza di rilevamento (metri)", distDesc = "Distanza massima per attivare saluti e reazioni passando vicino (1m a 10m).",
        subRea = "Reazioni di Prossimita e Urto (0-10)",
        r0Title = "0. Saluto cordiale (Prossimita)", r0Desc = "Gli NPC guardano V e salutano gentilmente passando vicino.",
        r1Title = "1. Paura e dietrofront veloce", r1Desc = "L'NPC reagisce con paura, si gira e si allontana velocemente di 5 metri.",
        r2Title = "2. Farsi da parte con paura", r2Desc = "L'NPC si sposta nervosamente di 2 metri di lato per lasciar passare V.",
        r3Title = "3. All'urto: Caduta a terra e insulto", r3Desc = "Probabilita diretta (0-10) che V cada a terra con un insulto dopo un urto.",
        r4Title = "4. Battute acide di Night City (Prossimita)", r4Desc = "Gli NPC guardano V e lanciano commenti sarcastici o provocatori tipici di Night City.",
        bodyTitle = "Resistenza da Costituzione (Max -50%)", bodyDesc = "L'attributo Costituzione di V riduce la probabilita di caduta all'urto fino al 50% al livello 20."
    },
    [7] = { -- 7. Polski
        subGen = "Ogolne i Kolizje",
        enTitle = "Wlacz LifeNPC", enDesc = "Wlacza lub wylacza dynamiczne reakcje pobliskich NPC.",
        pauseTitle = "Pauza podczas poz i scen", pauseDesc = "Automatycznie wstrzymuje glosy i kolizje NPC podczas poz AMM/OpenSex, workspotow i scen.",
        tgtTitle = "Objete NPC", tgtDesc = "Wybierz, czy reakcje dotycza tylko przechodniow, czy wszystkich NPC (bez misji).",
        tgtOpts = { "Tylko przechodnie (Crowd)", "Wszyscy NPC (bez misji)" },
        colTitle = "Fizyczna bariera zderzen", colDesc = "Wlacza fizyczna kolizje miedzy V a NPC (wymagana do zderzen).",
        lookTitle = "Spojrzenie glowy i oczu na V", lookDesc = "Sprawia, ze NPC zwracaja glowe i oczy w strone V podczas reakcji.",
        distTitle = "Dystans wykrywania (metry)", distDesc = "Maksymalna odleglosc aktywacji powitan i reakcji przy mijaniu (1m do 10m).",
        subRea = "Reakcje Bliskosci i Zderzenia (0-10)",
        r0Title = "0. Uprzejme powitanie (Bliskosc)", r0Desc = "NPC patrza na V i uprzejmie witaja przy mijaniu.",
        r1Title = "1. Strach i szybki odwrot", r1Desc = "NPC reaguje strachem, odwraca sie i szybko oddala na 5 metrow.",
        r2Title = "2. Ustapienie drogi ze strachem", r2Desc = "NPC nerwowo odsuwa sie 2 metry w bok, aby przepuscic V.",
        r3Title = "3. Przy zderzeniu: Upadek i obelga", r3Desc = "Bezposrednia szansa (0-10) na upadek V z obelga przy zderzeniu.",
        r4Title = "4. Zlosliwe teksty Night City (Bliskosc)", r4Desc = "NPC patrza na V i rzucaja sarkastyczne lub prowokujace uwagi w stylu Night City.",
        bodyTitle = "Odpornosc Kondycji (Maks. -50%)", bodyDesc = "Atrybut Kondycji V zmniejsza szanse na upadek przy zderzeniu nawet o 50% na poziomie 20."
    },
    [8] = { -- 8. Russian
        subGen = "Общие и столкновения",
        enTitle = "Включить LifeNPC", enDesc = "Включает или отключает динамические реакции ближайших NPC.",
        pauseTitle = "Пауза во время поз и сцен", pauseDesc = "Автоматически отключает голоса и столкновения NPC во время поз AMM/OpenSex и сцен.",
        tgtTitle = "Затронутые NPC", tgtDesc = "Выберите, применяются ли реакции только к пешеходам или ко всем NPC (без квестов).",
        tgtOpts = { "Только пешеходы (Crowd)", "Все NPC (без квестов)" },
        colTitle = "Физический барьер столкновений", colDesc = "Включает физическое столкновение между V и NPC (нужно для толчков).",
        lookTitle = "Взгляд головы и глаз на V", lookDesc = "Заставляет NPC поворачивать голову и глаза к V при реакции.",
        distTitle = "Дистанция обнаружения (метры)", distDesc = "Максимальная дистанция для приветствий и реакций при проходе рядом (1м - 10м).",
        subRea = "Реакции сближения и столкновения (0-10)",
        r0Title = "0. Дружеское приветствие (Сближение)", r0Desc = "NPC смотрят на V и вежливо здороваются при проходе рядом.",
        r1Title = "1. Страх и быстрый разворот", r1Desc = "NPC пугается, разворачивается и быстро отходит на 5 метров.",
        r2Title = "2. Уступить дорогу в страхе", r2Desc = "NPC нервно отходит на 2 метра в сторону, пропуская V.",
        r3Title = "3. При столкновении: Падение и оскорбление", r3Desc = "Прямой шанс (0-10) падения V на землю с оскорблением при столкновении.",
        r4Title = "4. Дерзкие фразы Найт-Сити (Сближение)", r4Desc = "NPC смотрят на V и бросают саркастичные или провокационные реплики в духе Найт-Сити.",
        bodyTitle = "Сопротивление Телосложения (Макс. -50%)", bodyDesc = "Характеристика Телосложения Ви снижает шанс падения при столкновении до 50% на 20 уровне."
    },
    [9] = { -- 9. Ukrainian
        subGen = "Загальні та зіткнення",
        enTitle = "Увімкнути LifeNPC", enDesc = "Вмикає або вимикає динамічні реакції найближчих NPC.",
        pauseTitle = "Пауза під час поз і сцен", pauseDesc = "Автоматично вимикає голоси та зіткнення NPC під час поз AMM/OpenSex і сцен.",
        tgtTitle = "Задіяні NPC", tgtDesc = "Оберіть, чи діють реакції лише на пішоходів, чи на всіх NPC (без квестів).",
        tgtOpts = { "Лише пішоходи (Crowd)", "Усі NPC (без квестів)" },
        colTitle = "Фізичний бар'єр зіткнень", colDesc = "Вмикає фізичне зіткнення між V та NPC (потрібно для поштовхів).",
        lookTitle = "Погляд голови та очей на V", lookDesc = "Змушує NPC повертати голову та очі до V під час реакції.",
        distTitle = "Дистанція виявлення (метри)", distDesc = "Максимальна дистанція для привітань і реакцій при проході поруч (1м - 10м).",
        subRea = "Реакції наближення та зіткнення (0-10)",
        r0Title = "0. Дружнє привітання (Наближення)", r0Desc = "NPC дивляться на V і ввічливо вітаються при проході поруч.",
        r1Title = "1. Страх і швидкий розворот", r1Desc = "NPC лякається, розвертається і швидко відходить на 5 метрів.",
        r2Title = "2. Поступитися дорогою зі страхом", r2Desc = "NPC нервово відходить на 2 метри вбік, пропускаючи V.",
        r3Title = "3. При зіткненні: Падіння та образа", r3Desc = "Прямий шанс (0-10) падіння V на землю з образою при зіткненні.",
        r4Title = "4. Зухвалі фрази Найт-Сіті (Наближення)", r4Desc = "NPC дивляться на V і кидають саркастичні або провокаційні репліки в стилі Найт-Сіті.",
        bodyTitle = "Опір Статури (Макс. -50%)", bodyDesc = "Атрибут Статури Ві зменшує шанс падіння при зіткненні до 50% на 20 рівні."
    },
    [10] = { -- 10. Czech
        subGen = "Obecne a Kolize",
        enTitle = "Povolit LifeNPC", enDesc = "Zapne nebo vypne dynamicke reakce okolnich NPC.",
        pauseTitle = "Pozastavit behem poz a scen", pauseDesc = "Automaticky pozastavi hlasy a kolize NPC behem poz AMM/OpenSex, workspotu a scen.",
        tgtTitle = "Ovlivnena NPC", tgtDesc = "Vyberte, zda reakce plati jen pro chodce nebo vsechna NPC (mimo ukoly).",
        tgtOpts = { "Pouze chodci (Crowd)", "Vsechna NPC (mimo ukoly)" },
        colTitle = "Fyzicka kolizni bariera", colDesc = "Zapne fyzickou kolizi mezi V a NPC (nutne pro srazky).",
        lookTitle = "Pohled hlavy a oci na V", lookDesc = "NPC pri reakci otoci hlavu a oci smerem k V.",
        distTitle = "Detekcni vzdalenost (metry)", distDesc = "Maximalni vzdalenost pro spusteni pozdravu a reakci (1m az 10m).",
        subRea = "Reakce pri priblizeni a srazce (0-10)",
        r0Title = "0. Pratelsky pozdrav (Blizkost)", r0Desc = "NPC se podivaji na V a slusne pozdravi pri mijeni.",
        r1Title = "1. Strach a rychly ustup", r1Desc = "NPC zareaguje se strachem, otoci se a rychle ustoupi o 5 metru.",
        r2Title = "2. Ustup z cesty se strachem", r2Desc = "NPC nervozne ustoupi o 2 metry stranou, aby pustilo V.",
        r3Title = "3. Pri srazce: Pad na zem a urazka", r3Desc = "Prima sance (0-10), ze V pri srazce upadne na zem s urazkou.",
        r4Title = "4. Ustepacne hlasky Night City (Blizkost)", r4Desc = "NPC se podivaji na V a pronesou sarkastickou ci provokativni poznamku.",
        bodyTitle = "Odolnost Konstituce (Max -50%)", bodyDesc = "Atribut Konstituce V snizuje sanci na pad pri srazce az o 50% na urovni 20."
    },
    [11] = { -- 11. Hungarian
        subGen = "Altalanos es Utkozesek",
        enTitle = "LifeNPC engedelyezese", enDesc = "Be- vagy kikapcsolja a kozeli NPC-k dinamikus reakcioit.",
        pauseTitle = "Szunet pozok es jelenetek alatt", pauseDesc = "Automatikusan szunetelteti az NPC hangokat es utkozeseket AMM/OpenSex pozok alatt.",
        tgtTitle = "Erintett NPC-k", tgtDesc = "Valaszd ki, hogy a reakciok csak gyalogosokra vagy minden nem-kuldetes NPC-re vonatkozzanak.",
        tgtOpts = { "Csak gyalogosok (Crowd)", "Minden NPC (kuldetes nelkul)" },
        colTitle = "Fizikai utkozesgat", colDesc = "Engedelyezi a fizikai utkozest V es az NPC-k kozott.",
        lookTitle = "Fej- es szemforditas V fele", lookDesc = "Az NPC-k V fele forditjak a fejuket es szemuket reakciokor.",
        distTitle = "Eszlelesi tavolsag (meter)", distDesc = "Maximalis tavolsag az udvozlesek es reakciok kivaltsahoz (1m - 10m).",
        subRea = "Kozelsegi es Utkozesi Reakciok (0-10)",
        r0Title = "0. Baratsagos udvozles (Kozelseg)", r0Desc = "Az NPC-k V-re neznek es udvariasan koszonnek elhaladaskor.",
        r1Title = "1. Felelem es gyors elfordulas", r1Desc = "Az NPC megijed, megfordul es gyorsan tavolodik 5 metert.",
        r2Title = "2. Felrehuzodas felelemmel", r2Desc = "Az NPC idegesen 2 metert felrelep, hogy elengedje V-t.",
        r3Title = "3. Utkozeskor: Eleses es sertes", r3Desc = "Kozvetlen esely (0-10), hogy V elesik es sertest kap utkozeskor.",
        r4Title = "4. Csipos Night City beszolasok (Kozelseg)", r4Desc = "Az NPC-k V-re neznek es szarkasztikus vagy provokalo megjegyzest tesznek.",
        bodyTitle = "Testalkat ellenallas (Max -50%)", bodyDesc = "V Testalkat tulajdonsaga akar 50%-kal csokkenti az eleses eselyet utkozeskor 20-as szinten."
    },
    [12] = { -- 12. Turkish
        subGen = "Genel ve Carpisma",
        enTitle = "LifeNPC'yi Etkinlestir", enDesc = "Yakindaki NPC'lerin dinamik tepkilerini acar veya kapatir.",
        pauseTitle = "Poz ve sahnelerde duraklat", pauseDesc = "AMM/OpenSex pozlari, workspotlar ve sahneler sirasinda NPC seslerini ve carpismalari duraklatir.",
        tgtTitle = "Etkilenen NPC'ler", tgtDesc = "Tepkilerin yalnizca yayalara mi yoksa gorev disi tum NPC'lere mi uygulanacagini secin.",
        tgtOpts = { "Yalnizca yayalar (Crowd)", "Tum NPC'ler (gorev disi)" },
        colTitle = "Fiziksel carpisma bariyeri", colDesc = "V ile NPC'ler arasinda fiziksel carpismayi etkinlestirir.",
        lookTitle = "V'ye dogru bas ve goz bakisi", lookDesc = "NPC'lerin tepki verirken baslarini ve gozlerini V'ye cevirmesini saglar.",
        distTitle = "Algilama mesafesi (metre)", distDesc = "Yakindan gecerken selamlama ve tepkileri tetikleme mesafesi (1m - 10m).",
        subRea = "Yakinlik ve Carpisma Tepkileri (0-10)",
        r0Title = "0. Dostca selamlama (Yakinlik)", r0Desc = "NPC'ler V'ye bakar ve yakindan gecerken nazikce selam verir.",
        r1Title = "1. Korku ve hizlica arkasini donme", r1Desc = "NPC korkuyla tepki verir, arkasini doner ve 5 metre hizla uzaklasir.",
        r2Title = "2. Korkuyla kenara cekilme", r2Desc = "NPC gergin bir sekilde V'ye yol vermek icin 2 metre yana cekilir.",
        r3Title = "3. Carpismada: Yere dusme ve hakaret", r3Desc = "Carpisma aninda V'nin hakaretle yere dusme olasiligi (0-10).",
        r4Title = "4. Night City sokak tavri (Yakinlik)", r4Desc = "NPC'ler V'ye bakar ve alayci veya kiskirtici Night City sozleri soyler.",
        bodyTitle = "Vucut Ozelligi Direnci (Maks. -50%)", bodyDesc = "V'nin Vucut ozelligi, 20. seviyede carpismada dusme olasiligini %50'ye kadar azaltir."
    },
    [13] = { -- 13. Simplified Chinese
        subGen = "常规与碰撞",
        enTitle = "启用 LifeNPC", enDesc = "启用或禁用附近 NPC 的动态反应。",
        pauseTitle = "姿势与场景期间暂停", pauseDesc = "在 AMM/OpenSex 姿势、交互点及过场动画期间自动暂停 NPC 语音和碰撞。",
        tgtTitle = "受影响的 NPC", tgtDesc = "选择反应仅适用于普通行人还是所有非任务 NPC。",
        tgtOpts = { "仅行人 (Crowd)", "所有 NPC (非任务)" },
        colTitle = "物理碰撞屏障", colDesc = "启用 V 与 NPC 之间的物理碰撞（发生撞击所需）。",
        lookTitle = "头部与视线看向 V", lookDesc = "使 NPC 在做出反应时将头部和视线转向 V。",
        distTitle = "检测距离（米）", distDesc = "路过时触发问候和反应的最大距离（1米至10米）。",
        subRea = "接近与碰撞反应 (0-10)",
        r0Title = "0. 友好问候（接近）", r0Desc = "NPC 路过附近时会看向 V 并礼貌问候。",
        r1Title = "1. 恐惧并快速转身离开", r1Desc = "NPC 惊恐反应，转身并快速远离 5 米。",
        r2Title = "2. 害怕地让路", r2Desc = "NPC 紧张地向旁退开 2 米为 V 让路。",
        r3Title = "3. 碰撞时：倒地并辱骂", r3Desc = "碰撞时 V 被撞倒并遭到辱骂的直接概率 (0-10)。",
        r4Title = "4. 夜之城街头态度（接近）", r4Desc = "NPC 看向 V 并说出讽刺、粗犷或挑衅性的夜之城街头台词。",
        bodyTitle = "肉体属性抗性（最高 -50%）", bodyDesc = "V 的肉体属性可在 20 级时将碰撞倒地的概率最高降低 50%。"
    },
    [14] = { -- 14. Traditional Chinese
        subGen = "一般與碰撞",
        enTitle = "啟用 LifeNPC", enDesc = "啟用或停用附近 NPC 的動態反應。",
        pauseTitle = "姿勢與場景期間暫停", pauseDesc = "在 AMM/OpenSex 姿勢、互動點及過場動畫期間自動暫停 NPC 語音和碰撞。",
        tgtTitle = "受影響的 NPC", tgtDesc = "選擇反應僅適用於一般行人或所有非任務 NPC。",
        tgtOpts = { "僅行人 (Crowd)", "所有 NPC (非任務)" },
        colTitle = "物理碰撞屏障", colDesc = "啟用 V 與 NPC 之間的物理碰撞（發生撞擊所需）。",
        lookTitle = "頭部與視線看向 V", lookDesc = "使 NPC 在做出反應時將頭部與視線轉向 V。",
        distTitle = "偵測距離（公尺）", distDesc = "經過時觸發問候與反應的最大距離（1公尺至10公尺）。",
        subRea = "接近與碰撞反應 (0-10)",
        r0Title = "0. 友善問候（接近）", r0Desc = "NPC 經過附近時會看向 V 並禮貌問候。",
        r1Title = "1. 恐懼並快速轉身離開", r1Desc = "NPC 驚恐反應，轉身並快速遠離 5 公尺。",
        r2Title = "2. 害怕地讓路", r2Desc = "NPC 緊張地向旁退開 2 公尺為 V 讓路。",
        r3Title = "3. 碰撞時：倒地並辱罵", r3Desc = "碰撞時 V 被撞倒並遭到辱罵的直接機率 (0-10)。",
        r4Title = "4. 夜城街頭態度（接近）", r4Desc = "NPC 看向 V 並說出諷刺、粗獷或挑釁性的夜城街頭台詞。",
        bodyTitle = "肉體屬性抗性（最高 -50%）", bodyDesc = "V 的肉體屬性可在 20 級時將碰撞倒地的機率最高降低 50%。"
    },
    [15] = { -- 15. Japanese
        subGen = "一般・衝突設定",
        enTitle = "LifeNPC を有効化", enDesc = "近くのNPCのダイナミックなリアクションを有効/無効にします。",
        pauseTitle = "ポーズ・シーン中は一時停止", pauseDesc = "AMM/OpenSex のポーズやワークスポット、シーン中はNPCの音声と衝突を自動停止します。",
        tgtTitle = "対象NPC", tgtDesc = "歩行者のみか、クエスト以外の全NPCに適用するか選択します。",
        tgtOpts = { "歩行者のみ (Crowd)", "全NPC (クエスト除く)" },
        colTitle = "物理衝突バリア", colDesc = "VとNPCの物理的な衝突を有効にします（ぶつかり判定に必要）。",
        lookTitle = "Vへの頭と視線の追従", lookDesc = "リアクション時にNPCが頭と目をVの方へ向けます。",
        distTitle = "検知距離 (メートル)", distDesc = "すれ違い時に挨拶や反応が発生する最大距離 (1m〜10m)。",
        subRea = "接近・衝突リアクション (0-10)",
        r0Title = "0. 友好的な挨拶 (接近)", r0Desc = "近くを通るとNPCがVを見て丁寧に挨拶します。",
        r1Title = "1. 恐怖と素早い立ち去り", r1Desc = "NPCが怯えて振り返り、5メートル素早く離れます。",
        r2Title = "2. 怯えて道を譲る", r2Desc = "NPCが緊張しながら2メートル横に避けてVに道を譲ります。",
        r3Title = "3. 衝突時：転倒と罵声", r3Desc = "ぶつかった際にVが罵声とともに転倒する確率 (0-10)。",
        r4Title = "4. ナイトシティ風の皮肉・挑発 (接近)", r4Desc = "NPCがVを見て皮肉めいた挑発的なストリート発言をします。",
        bodyTitle = "肉体能力値の耐性 (最大 -50%)", bodyDesc = "Vの肉体レベルが高いほど衝突時の転倒確率が下がります（レベル20で最大50%軽減）。"
    },
    [16] = { -- 16. Korean
        subGen = "일반 및 충돌",
        enTitle = "LifeNPC 활성화", enDesc = "주변 NPC의 역동적인 반응을 켜거나 끕니다.",
        pauseTitle = "포즈 및 장면 중 일시 정지", pauseDesc = "AMM/OpenSex 포즈, 워크스팟 및 컷신 중에는 NPC 음성과 충돌을 자동으로 일시 정지합니다.",
        tgtTitle = "적용 대상 NPC", tgtDesc = "보행자에게만 적용할지 퀘스트 외 모든 NPC에게 적용할지 선택합니다.",
        tgtOpts = { "보행자만 (Crowd)", "모든 NPC (퀘스트 제외)" },
        colTitle = "물리적 충돌 장벽", colDesc = "V와 NPC 간의 물리적 충돌을 활성화합니다 (부딪힘에 필요).",
        lookTitle = "V를 향한 고개 및 시선", lookDesc = "NPC가 반응할 때 고개와 눈을 V 쪽으로 돌립니다.",
        distTitle = "감지 거리 (미터)", distDesc = "지나갈 때 인사 및 반응이 발생하는 최대 거리 (1m~10m).",
        subRea = "접근 및 충돌 반응 (0-10)",
        r0Title = "0. 친절한 인사 (접근)", r0Desc = "가까이 지나갈 때 NPC가 V를 보며 정중히 인사합니다.",
        r1Title = "1. 공포 및 빠른 회피", r1Desc = "NPC가 겁을 먹고 돌아서서 5미터 빠르게 멀어집니다.",
        r2Title = "2. 겁먹고 길 비켜주기", r2Desc = "NPC가 긴장하며 옆으로 2미터 비켜서 V를 지나가게 합니다.",
        r3Title = "3. 충돌 시: 넘어짐 및 욕설", r3Desc = "부딪혔을 때 V가 욕설과 함께 넘어질 직접 확률 (0-10).",
        r4Title = "4. 나이트 시티 거친 반응 (접근)", r4Desc = "NPC가 V를 보며 냉소적이거나 도발적인 나이트 시티식 멘트를 던집니다.",
        bodyTitle = "신체 능력치 저항 (최대 -50%)", bodyDesc = "V의 신체 능력치가 높을수록 충돌 시 넘어질 확률이 감소합니다 (레벨 20에서 최대 50% 감소)."
    },
    [17] = { -- 17. Hindi (Hinglish)
        subGen = "General aur Takkar (Collisions)",
        enTitle = "LifeNPC Chalu Karein", enDesc = "Paas ke NPCs ke dynamic reactions ko chalu ya band karein.",
        pauseTitle = "Poses aur scenes mein pause karein", pauseDesc = "AMM/OpenSex poses, workspots aur cutscenes ke dauran NPC ki aawaz aur takkar ko auto-pause karein.",
        tgtTitle = "Prabhavit NPCs", tgtDesc = "Chunein ki reactions sirf paidal chalne walon par hon ya sabhi non-quest NPCs par.",
        tgtOpts = { "Sirf Paidal (Crowd)", "Sabhi NPCs (non-quest)" },
        colTitle = "Physical Takkar Barrier", colDesc = "V aur NPCs ke beech physical takkar chalu karein.",
        lookTitle = "V ki taraf sir aur aankhon ka dekhna", lookDesc = "Reaction ke waqt NPCs apna sir aur aankhein V ki taraf ghumate hain.",
        distTitle = "Pehchan ki doori (meters)", distDesc = "Paas se guzarne par greeting aur reaction ki adhiktam doori (1m se 10m).",
        subRea = "Paas Aane aur Takkar ke Reactions (0-10)",
        r0Title = "0. Pyar bhara namaste (Proximity)", r0Desc = "NPCs paas se guzarne par V ko dekhte hain aur pyar se greet karte hain.",
        r1Title = "1. Dar aur turant mud kar bhaagna", r1Desc = "NPC dar kar mudta hai aur tezi se 5 meter door chala jaata hai.",
        r2Title = "2. Dar ke maare rasta dena", r2Desc = "NPC ghabra kar V ko rasta dene ke liye 2 meter side mein hat jaata hai.",
        r3Title = "3. Takkar par: Girna aur gaali", r3Desc = "Takkar hone par V ke gaali ke saath zameen par girne ka seedha chance (0-10).",
        r4Title = "4. Night City street attitude (Proximity)", r4Desc = "NPCs V ko dekhte hain aur teekhe ya sarcastic Night City comments bolte hain.",
        bodyTitle = "Body Attribute Resistance (Max -50%)", bodyDesc = "V ka Body attribute level 20 par takkar se girne ka chance 50% tak kam kar deta hai."
    }
}

local function buildLifeNPCOptions(nativeSettings)
    local fallbackIdx = 1
    local t = LOCALES[config.language] or LOCALES[fallbackIdx]

    nativeSettings.addSubcategory("/lifenpc/general", t.subGen)

    nativeSettings.addSwitch(
        "/lifenpc/general",
        t.enTitle,
        t.enDesc,
        config.enabled,
        DEFAULTS.enabled,
        function(value) config.enabled = value; saveConfig() end
    )

    nativeSettings.addSwitch(
        "/lifenpc/general",
        t.pauseTitle,
        t.pauseDesc,
        config.pauseInScenes,
        DEFAULTS.pauseInScenes,
        function(value) config.pauseInScenes = value; saveConfig() end
    )

    nativeSettings.addSelectorString(
        "/lifenpc/general",
        t.tgtTitle,
        t.tgtDesc,
        t.tgtOpts,
        config.targetMode,
        DEFAULTS.targetMode,
        function(index) config.targetMode = index; saveConfig() end
    )

    nativeSettings.addSwitch(
        "/lifenpc/general",
        t.colTitle,
        t.colDesc,
        config.physicalCollision,
        DEFAULTS.physicalCollision,
        function(value) config.physicalCollision = value; saveConfig() end
    )

    nativeSettings.addSwitch(
        "/lifenpc/general",
        t.lookTitle,
        t.lookDesc,
        config.headLookAt,
        DEFAULTS.headLookAt,
        function(value) config.headLookAt = value; saveConfig() end
    )

    nativeSettings.addRangeInt(
        "/lifenpc/general",
        t.distTitle,
        t.distDesc,
        1, 10, 1,
        config.maxDistance,
        DEFAULTS.maxDistance,
        function(value) config.maxDistance = value; saveConfig() end
    )

    nativeSettings.addSubcategory("/lifenpc/reactions", t.subRea)

    nativeSettings.addRangeInt(
        "/lifenpc/reactions",
        t.r0Title,
        t.r0Desc,
        0, 10, 1,
        config.greetingChance,
        DEFAULTS.greetingChance,
        function(value) config.greetingChance = value; saveConfig() end
    )

    nativeSettings.addRangeInt(
        "/lifenpc/reactions",
        t.r4Title,
        t.r4Desc,
        0, 10, 1,
        config.nightCityBanterChance,
        DEFAULTS.nightCityBanterChance,
        function(value) config.nightCityBanterChance = value; saveConfig() end
    )

    nativeSettings.addRangeInt(
        "/lifenpc/reactions",
        t.r1Title,
        t.r1Desc,
        0, 10, 1,
        config.fearTurnChance,
        DEFAULTS.fearTurnChance,
        function(value) config.fearTurnChance = value; saveConfig() end
    )

    nativeSettings.addRangeInt(
        "/lifenpc/reactions",
        t.r2Title,
        t.r2Desc,
        0, 10, 1,
        config.stepAsideChance,
        DEFAULTS.stepAsideChance,
        function(value) config.stepAsideChance = value; saveConfig() end
    )

    nativeSettings.addRangeInt(
        "/lifenpc/reactions",
        t.r3Title,
        t.r3Desc,
        0, 10, 1,
        config.bumpKnockdownChance,
        DEFAULTS.bumpKnockdownChance,
        function(value) config.bumpKnockdownChance = value; saveConfig() end
    )

        nativeSettings.addSwitch(
        "/lifenpc/reactions",
        t.bodyTitle or "Body Attribute Resistance (Max -50%)",
        t.bodyDesc or "V's Body attribute reduces bump knockdown chance by up to 50% at Body 20.",
        config.bodyResistance,
        DEFAULTS.bodyResistance,
        function(value) config.bodyResistance = value; saveConfig() end
    )

end

local function buildSettings()
    local nativeSettings = GetMod("nativeSettings")
    if not nativeSettings then
        log("Native Settings UI not detected.")
        return
    end

    nativeSettings.addTab("/lifenpc", "LifeNPC")
    nativeSettings.addSubcategory("/lifenpc/lang", "Language / Idioma")

    nativeSettings.addSelectorString(
        "/lifenpc/lang",
        "Language / Idioma",
        "Select menu language.",
        LANG_NAMES,
        config.language,
        DEFAULTS.language,
        function(index)
            config.language = index
            saveConfig()
            nativeSettings.removeSubcategory("/lifenpc/general")
            nativeSettings.removeSubcategory("/lifenpc/reactions")
            buildLifeNPCOptions(nativeSettings)
        end
    )

    buildLifeNPCOptions(nativeSettings)
end

registerForEvent("onInit", function()
    loadConfig()
    pcall(buildSettings)
    log("v" .. MOD_VERSION .. " loaded.")
end)

registerForEvent("onUpdate", function(delta)
    if not config.enabled then return end

    local sysHandler = Game.GetSystemRequestsHandler()
    if not sysHandler or sysHandler:IsPreGame() or sysHandler:IsGamePaused() then
        spawnGraceTimer = 0
        return
    end

    local player = Game.GetPlayer()
    if not player then
        spawnGraceTimer = 0
        return
    end

    if spawnGraceTimer < 3.0 then
        spawnGraceTimer = spawnGraceTimer + delta
        return
    end

    if isPlayerBusyInScene(player) then
        return
    end

    local now = os.clock()
    if knockdownClearTime > 0 and now >= knockdownClearTime then
        knockdownClearTime = 0
        local seSystem = Game.GetStatusEffectSystem()
        if seSystem then
            seSystem:RemoveStatusEffect(player:GetEntityID(), "BaseStatusEffect.Knockdown")
        end
    end

      collisionTimer = collisionTimer + delta
    if collisionTimer >= 0.05 then
        collisionTimer = 0
        applyCollisionBarrier(player)

        
        if config.headLookAt then
            pcall(function()
                local camSys = Game.GetCameraSystem()
                if camSys and not player:IsAiming() and Game.GetMountedVehicle(player) == nil then
                    local camPos = camSys:GetActiveCameraWorldTransform().Position
                    local pPos = player:GetWorldPosition()
                    local eyeZ = pPos.z + 1.6
                    local dx = camPos.x - pPos.x
                    local dy = camPos.y - pPos.y
                    local dz = camPos.z - eyeZ
                    local dist = math.sqrt(dx * dx + dy * dy + dz * dz)

                    local target = camPos
                    if dist > 0.60 then
                        local scale = 3.0 / dist
                        target = Vector4.new(pPos.x + dx * scale, pPos.y + dy * scale, eyeZ + dz * scale, 1.0)
                    end

                    local function makeCamLookEvent(prio)
                        local ev = LookAtAddEvent.new()
                        local wp = WorldPosition.new()
                        WorldPosition.SetVector4(wp, target)
                        ev:SetPositionProvider(IPositionProvider.CreateStaticPositionProvider(wp))
                        ev.bodyPart = CName.new("Eyes")
                        ev:SetLimits(
                            animLookAtLimitDegreesType.Wide,
                            animLookAtLimitDegreesType.Wide,
                            animLookAtLimitDistanceType.Normal,
                            animLookAtLimitDistanceType.Normal
                        )
                        local req = ev.request
                        req.calculatePositionInParentSpace = true
                        req.transitionSpeed = 66.6
                        req.hasOutTransition = true
                        req.outTransitionSpeed = 66.6
                        req.priority = prio
                        ev.request = req

                        local headPart = LookAtPartRequest.new()
                        headPart.partName = CName.new("Head")
                        headPart.weight = 0.1
                        headPart.suppress = 1.0

                        local chestPart = LookAtPartRequest.new()
                        chestPart.partName = CName.new("Chest")
                        chestPart.weight = 2.0
                        chestPart.suppress = 0.0

                        ev:SetAdditionalPartsArray({ headPart, chestPart })
                        return ev
                    end

                    if not camLookLowEvent or not camLookHighEvent or camLookLowEvent.outLookAtRef.id == -1 or camLookHighEvent.outLookAtRef.id == -1 then
                        if camLookLowEvent then LookAtRemoveEvent.QueueRemoveLookatEvent(player, camLookLowEvent) end
                        if camLookHighEvent then LookAtRemoveEvent.QueueRemoveLookatEvent(player, camLookHighEvent) end
                        camLookLowEvent = makeCamLookEvent(-100)
                        camLookHighEvent = makeCamLookEvent(1000)
                        player:QueueEvent(camLookLowEvent)
                        player:QueueEvent(camLookHighEvent)
                        camLookAppliedTarget = target
                    elseif camLookAppliedTarget and camLookLowEvent.targetPositionProvider and camLookHighEvent.targetPositionProvider then
                        local offX = target.x - camLookAppliedTarget.x
                        local offY = target.y - camLookAppliedTarget.y
                        local offZ = target.z - camLookAppliedTarget.z
                        if (offX * offX + offY * offY + offZ * offZ) > 0.0001 then
                            local curLow = camLookLowEvent.targetPositionProvider:GetWorldOffset()
                            camLookLowEvent.targetPositionProvider:SetWorldOffset(Vector4.new(curLow.x + offX, curLow.y + offY, curLow.z + offZ, 1.0))
                            local curHigh = camLookHighEvent.targetPositionProvider:GetWorldOffset()
                            camLookHighEvent.targetPositionProvider:SetWorldOffset(Vector4.new(curHigh.x + offX, curHigh.y + offY, curHigh.z + offZ, 1.0))
                            camLookAppliedTarget = target
                        end
                    end
                end
            end)
        end
    end


    reactionTimer = reactionTimer + delta
    if reactionTimer < 0.25 then return end

    reactionTimer = 0

    if config.headLookAt then
        for id, data in pairs(activeLookAts) do
            if now >= data.untilTime or not data.entity or data.entity:IsDead() then
                activeLookAts[id] = nil
            else
                sendLookAtEvents(data.entity, player)
            end
        end
    end

    local searchQuery = Game["TSQ_ALL;"]()
    searchQuery.maxDistance = config.maxDistance
    local success, targets = Game.GetTargetingSystem():GetTargetParts(player, searchQuery)

    if success and targets then
        for _, part in ipairs(targets) do
            local ent = part:GetComponent():GetEntity()
            if isEligibleForReactions(ent) then
                local id = tostring(ent:GetEntityID().hash)
                if not reactedNPCs[id] or (now - reactedNPCs[id]) > 25.0 then
                    reactedNPCs[id] = now

                    local totalWeight = config.greetingChance + config.nightCityBanterChance + config.fearTurnChance + config.stepAsideChance
                    if totalWeight > 0 then
                        local pick = math.random(1, totalWeight)
                        if pick <= config.greetingChance then
                            reactGreeting(ent, player)
                        elseif pick <= (config.greetingChance + config.nightCityBanterChance) then
                            reactNightCityBanter(ent, player)
                        elseif pick <= (config.greetingChance + config.nightCityBanterChance + config.fearTurnChance) then
                            reactFearAndTurnAway(ent, player)
                        else
                            reactStepAsideFear(ent, player)
                        end
                    end
                end
            end
        end
    end
end)

-- Please read README.md for installation and mod details.
