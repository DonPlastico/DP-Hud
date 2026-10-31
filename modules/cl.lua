local QBCore = exports['qb-core']:GetCoreObject()

local hunger = 100
local thirst = 100
local cineToggleKey = nil
local minimapToggleKey = nil
local minimapManualVisible = false
local lastMinimapBorderState = false
local lastSpeed = 0
local vehicleHudVisible = false
local lastGear = 0
local lastAcceleration = 0
local isLimiterActive = false
local currentSpeedLimit = 0
local isSeatbeltOn = false -- Estado local para rastrear si el cinturón está puesto
local isHudHidden = false -- NUEVO: Control para ocultar el HUD desde otros scripts

-- Función auxiliar para obtener la dirección de la brújula (N, NE, E, SE, S, SO, O, NO)
local function GetCompassDirection()
    local heading = GetEntityHeading(PlayerPedId())
    local directions = {
        [0] = 'N', -- Norte
        [1] = 'NE', -- Noreste
        [2] = 'E', -- Este
        [3] = 'SE', -- Sureste
        [4] = 'S', -- Sur
        [5] = 'SW', -- Suroeste
        [6] = 'W', -- Oeste
        [7] = 'NW' -- Noroeste
    }
    -- Divide el círculo (360 grados) en 8 sectores de 45 grados.
    local directionIndex = math.floor(((heading + 22.5) % 360) / 45)
    return directions[directionIndex] or 'N'
end

local keyMap = {
    ["V"] = 0,
    ["PAGEUP"] = 10,
    ["PAGEDOWN"] = 11,
    ["ENTER"] = 18,
    ["Z"] = 20,
    ["C"] = 26,
    ["B"] = 29,
    ["Q"] = 44,
    ["R"] = 45,
    ["G"] = 47,
    ["F9"] = 56,
    ["F10"] = 57,
    ["X"] = 73,
    ["H"] = 74,
    ["."] = 81,
    [","] = 82,
    ["INSERT"] = 121,
    ["F5"] = 166,
    ["F6"] = 167,
    ["F7"] = 168,
    ["UP"] = 172,
    ["L"] = 182,
    ["HOME"] = 212,
    ["M"] = 244,
    ["Y"] = 246,
    ["N"] = 249,
    ["U"] = 303,
    ["K"] = 311
}

RegisterNetEvent('DP-Hud:setMinimapKey')
AddEventHandler('DP-Hud:setMinimapKey', function(key)
    if key and keyMap[key] then
        minimapToggleKey = keyMap[key]
    else
        minimapToggleKey = nil
    end
end)

RegisterNetEvent('DP-Hud:setCineKey')
AddEventHandler('DP-Hud:setCineKey', function(key)
    if key and keyMap[key] then
        cineToggleKey = keyMap[key]
    else
        cineToggleKey = nil
    end
end)

RegisterNUICallback('toggleMinimap', function(_, cb)
    minimapManualVisible = not minimapManualVisible
    if minimapManualVisible then
        DisplayRadar(true)
    else
        DisplayRadar(false)
    end
    cb('ok')
end)

RegisterNUICallback('setMinimapKey', function(data, cb)
    if data and data.key then
        minimapToggleKey = data.key
    end
    cb('ok')
end)

RegisterNetEvent("hud:client:UpdateNeeds")
AddEventHandler("hud:client:UpdateNeeds", function(newHunger, newThirst)
    hunger = newHunger
    thirst = newThirst
end)

-- Hilo para ocultar el HUD de munición nativo de GTA5/FiveM y enviar datos de arma al NUI
local lastWeaponHash = 0
local lastAmmoInClip = -1
local lastAmmoReserve = -1
local weaponHudVisible = false

-- Armas que no usan munición (no mostrar HUD)
local noAmmoWeapons = {
    [GetHashKey("WEAPON_UNARMED")] = true,
    [GetHashKey("WEAPON_KNIFE")] = true,
    [GetHashKey("WEAPON_NIGHTSTICK")] = true,
    [GetHashKey("WEAPON_HAMMER")] = true,
    [GetHashKey("WEAPON_BAT")] = true,
    [GetHashKey("WEAPON_CROWBAR")] = true,
    [GetHashKey("WEAPON_GOLFCLUB")] = true,
    [GetHashKey("WEAPON_BOTTLE")] = true,
    [GetHashKey("WEAPON_DAGGER")] = true,
    [GetHashKey("WEAPON_HATCHET")] = true,
    [GetHashKey("WEAPON_MACHETE")] = true,
    [GetHashKey("WEAPON_SWITCHBLADE")] = true,
    [GetHashKey("WEAPON_POOLCUE")] = true,
    [GetHashKey("WEAPON_WRENCH")] = true,
    [GetHashKey("WEAPON_BATTLEAXE")] = true,
    [GetHashKey("WEAPON_STONE_HATCHET")] = true
}

Citizen.CreateThread(function()
    while true do
        Citizen.Wait(0)
        local ped = PlayerPedId()

        -- Ocultar componentes HUD nativos de GTA5 cada frame
        HideHudComponentThisFrame(2) -- Reticle / punto de mira
        HideHudComponentThisFrame(3) -- Ammo counter nativo
        HideHudComponentThisFrame(20) -- Weapon icon / arma abajo derecha

        -- GetCurrentPedWeapon devuelve (hash, true/false si lleva arma)
        local isArmed = IsPedArmed(ped, 7) -- 7 = cualquier arma en mano
        local weaponHash = GetSelectedPedWeapon(ped)

        if isArmed and weaponHash ~= 0 and not noAmmoWeapons[weaponHash] then
            -- GetAmmoInClip devuelve (bool, ammoCount) en FiveM
            local _, ammoInClip = GetAmmoInClip(ped, weaponHash)
            local clipSize = GetWeaponClipSize(weaponHash)
            -- GetAmmoInPedWeapon devuelve el TOTAL acumulado (lo que gestiona QBCore/qb-weapons)
            local totalAmmo = GetAmmoInPedWeapon(ped, weaponHash)
            -- Reserva = total - cargador actual
            local reserveAmmo = math.max(0, totalAmmo - ammoInClip)

            -- Solo enviar mensaje si algo cambió (optimización)
            if weaponHash ~= lastWeaponHash or ammoInClip ~= lastAmmoInClip or reserveAmmo ~= lastAmmoReserve then
                lastWeaponHash = weaponHash
                lastAmmoInClip = ammoInClip
                lastAmmoReserve = reserveAmmo

                SendNUIMessage({
                    action = "updateWeaponHud",
                    show = true,
                    ammoInClip = ammoInClip,
                    clipSize = clipSize,
                    reserveAmmo = reserveAmmo
                })
                weaponHudVisible = true
            end
        else
            -- Sin arma de fuego en mano → ocultar HUD
            if weaponHudVisible then
                SendNUIMessage({
                    action = "updateWeaponHud",
                    show = false,
                    ammoInClip = 0,
                    clipSize = 0,
                    reserveAmmo = 0
                })
                weaponHudVisible = false
                lastWeaponHash = 0
                lastAmmoInClip = -1
                lastAmmoReserve = -1
            end
        end
    end
end)

Citizen.CreateThread(function()
    while true do
        local msec = 1000
        local ped = PlayerPedId()

        if not isHudHidden then
            SendNUIMessage({
                action = "u-hud",
                vida = GetEntityHealth(ped) - 100,
                hunger = hunger,
                thirst = thirst,
                escudo = GetPedArmour(ped),
                stamina = 100 - GetPlayerSprintStaminaRemaining(PlayerId()),
                oxigeno = GetPlayerUnderwaterTimeRemaining(PlayerId()) * 10,
                enVeh = IsPedInAnyVehicle(ped)
            })
            DisplayRadar(IsPedInAnyVehicle(ped) or minimapManualVisible)
        end
        Wait(msec)
    end
end)

-- Hilo para actualizar la información de la calle y la brújula
Citizen.CreateThread(function()
    while true do
        Citizen.Wait(500) -- Se actualiza cada 0.5 segundos para ahorrar recursos

        local ped = PlayerPedId()
        local coords = GetEntityCoords(ped)

        -- Obtener nombres de las calles
        local streetHash, crossingHash = GetStreetNameAtCoord(coords.x, coords.y, coords.z)
        local currentStreet = GetStreetNameFromHashKey(streetHash)
        local currentCrossing = GetStreetNameFromHashKey(crossingHash)

        -- Formatear la ubicación (muestra la calle actual o la intersección)
        local location = currentStreet
        -- Solo añade la intersección si no es 0 (no hay) y tiene un nombre válido
        if crossingHash ~= 0 and currentCrossing and currentCrossing ~= "" then
            location = location .. " / " .. currentCrossing
        end

        -- Obtener dirección de la brújula
        local compass = GetCompassDirection()

        -- Enviar el mensaje a la NUI
        SendNUIMessage({
            action = "updateStreetLabel", -- Nuevo action para JavaScript
            street = location,
            direction = compass
        })
    end
end)

CreateThread(function()
    while true do
        SetRadarBigmapEnabled(false, false)
        Wait(500)
    end
end)

CreateThread(function()
    local minimap = RequestScaleformMovie('minimap')
    if not HasScaleformMovieLoaded(minimap) then
        RequestScaleformMovie(minimap)
        while not HasScaleformMovieLoaded(minimap) do
            Wait(1)
        end
    end
end)

Citizen.CreateThread(function()
    SetMapZoomDataLevel(0, 0.96, 0.9, 0.08, 0.0, 0.0)
    SetMapZoomDataLevel(1, 1.6, 0.9, 0.08, 0.0, 0.0)
    SetMapZoomDataLevel(2, 8.6, 0.9, 0.08, 0.0, 0.0)
    SetMapZoomDataLevel(3, 12.3, 0.9, 0.08, 0.0, 0.0)
    SetMapZoomDataLevel(4, 22.3, 0.9, 0.08, 0.0, 0.0)
end)

-- Hilo de control continuo del minimapa (Visibilidad en vehículo/manual)
Citizen.CreateThread(function()
    while true do
        Citizen.Wait(100)

        local ped = PlayerPedId()
        SetRadarZoom(1100)

        local currentRadarVisible = IsPedInAnyVehicle(ped, true) or minimapManualVisible

        -- Si un script externo (concesionario) pidió ocultarlo, forzamos a apagarse
        if isHudHidden then
            currentRadarVisible = false
        end

        if currentRadarVisible ~= lastMinimapBorderState then
            lastMinimapBorderState = currentRadarVisible

            DisplayRadar(currentRadarVisible)

            SendNUIMessage({
                action = "toggleMinimapBorder",
                show = currentRadarVisible
            })
        else
            DisplayRadar(currentRadarVisible)
        end
    end
end)

Citizen.CreateThread(function()
    while true do
        Citizen.Wait(0)
        if minimapToggleKey and IsControlJustPressed(0, minimapToggleKey) then
            minimapManualVisible = not minimapManualVisible

            local currentRadarVisible = IsPedInAnyVehicle(PlayerPedId(), true) or minimapManualVisible

            lastMinimapBorderState = currentRadarVisible

            DisplayRadar(minimapManualVisible)

            SendNUIMessage({
                action = "toggleMinimapBorder",
                show = minimapManualVisible
            })
        end
    end
end)

local cineBarsVisible = false

Citizen.CreateThread(function()
    while true do
        Citizen.Wait(0)
        if cineToggleKey and IsControlJustPressed(0, cineToggleKey) then
            cineBarsVisible = not cineBarsVisible
            SendNUIMessage({
                action = "toggleCineBars",
                show = cineBarsVisible
            })
        end
    end
end)

-- Hilo de control principal para el HUD del vehículo
Citizen.CreateThread(function()
    while true do
        local ped = PlayerPedId()
        local delay = 500 -- Retraso por defecto (a pie)

        -- 1. Comprobar si el jugador está en un vehículo y el HUD NO está bloqueado
        if IsPedInAnyVehicle(ped, false) and not isHudHidden then
            local vehicle = GetVehiclePedIsIn(ped, false)
            local fuel = GetVehicleFuelLevel(vehicle) -- ¡NUEVO! Obtiene el nivel de combustible (0.0 a 100.0)
            local speed = GetEntitySpeed(vehicle) * 3.6
            local rpm = GetVehicleCurrentRpm(vehicle)
            local gear = GetVehicleCurrentGear(vehicle) -- Valor API de FiveM (0, 1, 2, 3...)
            local isEngineRunning = GetIsVehicleEngineRunning(vehicle)
            local throttle = GetControlValue(0, 71) -- Entrada de aceleración
            local brake = GetControlValue(0, 72) -- Entrada de freno

            delay = 5

            -- Lógica para el valor de las RPM (barra vacía si está parado)
            if speed < 0.5 then
                rpm = 0.0 -- Fija las RPM a 0.0 si el vehículo está esencialmente parado
            end

            -- LÓGICA SECUENCIAL PARA EL INDICADOR DE MARCHA

            local displayGear = lastGear

            local downshiftThresholds = {
                [6] = 100, -- De 6 a 5 (baja si la velocidad cae de 100)
                [5] = 80, -- De 5 a 4
                [4] = 60, -- De 4 a 3
                [3] = 30, -- De 3 a 2
                [2] = 10, -- De 2 a 1
                [1] = 2 -- De 1 a N (baja si la velocidad cae de 2)
            }

            if not isEngineRunning then
                displayGear = 0 -- Motor apagado = Neutral (FiveM 0)

            elseif gear > displayGear then
                displayGear = gear

            else
                for currentGear = 6, 1, -1 do
                    local nextGear = currentGear - 1
                    local threshold = downshiftThresholds[currentGear]

                    if displayGear == currentGear and speed < threshold and speed > 0.5 then
                        displayGear = nextGear
                        break
                    end
                end
            end

            -- Caso especial para Neutral (N) y Reversa (R)
            if speed < 1.0 and throttle < 0.1 and brake < 0.1 then
                displayGear = 0 -- Neutral si estamos parados y sin acelerar/frenar
            elseif GetVehicleCurrentRpm(vehicle) < 0.0 and speed < 5.0 then
                displayGear = -1 -- Usamos -1 para representar Reversa
            end

            -- 4. Formateo para la NUI
            local gearDisplay = "N"
            if displayGear == 0 then
                gearDisplay = "N"
            elseif displayGear == -1 then
                gearDisplay = "R"
            else
                -- Marchas de avance (1, 2, 3...)
                gearDisplay = tostring(displayGear)
            end

            -- Lógica para mostrar/actualizar el HUD
            if not vehicleHudVisible or math.abs(speed - lastSpeed) > 0.05 or displayGear ~= lastGear then
                SendNUIMessage({
                    action = "updateVehicleHud",
                    show = true,
                    speed = speed,
                    rpm = rpm,
                    gear = gearDisplay,
                    fuel = fuel -- ¡NUEVO! Enviamos el porcentaje de combustible
                })
                vehicleHudVisible = true
            end

            lastSpeed = speed
            lastGear = displayGear
        else
            -- Lógica para ocultar el HUD al bajarse
            if vehicleHudVisible then
                SendNUIMessage({
                    action = "updateVehicleHud",
                    show = false,
                    speed = 0,
                    rpm = 0.0,
                    gear = "N",
                    fuel = 0 -- Reseteamos el combustible al salir
                })
                vehicleHudVisible = false
            end
        end

        Citizen.Wait(delay)
    end
end)

-- Función auxiliar para enviar el estado del limitador al HUD (NUI)
local function SendLimiterStatus(active)
    SendNUIMessage({
        action = 'limiterStatus', -- El action que definimos en script.js
        active = active
    })
end

-- ==========================================================================
-- FUNCIONES GLOBALES PARA EXPORTS (LIMITADOR Y CRUCERO)
-- ==========================================================================
local isCruiseActive = false
local cruiseSpeed = 0

function ToggleLimiter()
    local ped = PlayerPedId()
    local vehicle = GetVehiclePedIsIn(ped, false)
    if vehicle == 0 or GetPedInVehicleSeat(vehicle, -1) ~= ped then
        return
    end

    isLimiterActive = not isLimiterActive

    if isLimiterActive then
        local currentSpeed = GetEntitySpeed(vehicle) * 3.6
        currentSpeedLimit = math.ceil(currentSpeed)
        QBCore.Functions.Notify("Limitador ACTIVO: " .. currentSpeedLimit .. " KM/H", "success", 2500)
    else
        currentSpeedLimit = 0
        SetVehicleMaxSpeed(vehicle, 999.0)
        QBCore.Functions.Notify("Limitador DESACTIVO", "error", 2500)
    end
    SendLimiterStatus(isLimiterActive)
end
exports('ToggleLimiter', ToggleLimiter)

function ToggleCruise()
    local ped = PlayerPedId()
    local vehicle = GetVehiclePedIsIn(ped, false)
    if vehicle == 0 or GetPedInVehicleSeat(vehicle, -1) ~= ped then
        return
    end

    isCruiseActive = not isCruiseActive

    if isCruiseActive then
        cruiseSpeed = GetEntitySpeed(vehicle)
        if cruiseSpeed > 5.0 then -- Solo se activa si vas a más de ~18 km/h
            QBCore.Functions.Notify("Crucero ACTIVO a " .. math.ceil(cruiseSpeed * 3.6) .. " KM/H", "success", 2500)
        else
            isCruiseActive = false
            QBCore.Functions.Notify("Vas demasiado lento para el crucero", "error", 2500)
        end
    else
        cruiseSpeed = 0
        QBCore.Functions.Notify("Crucero DESACTIVO", "error", 2500)
    end
end
exports('ToggleCruise', ToggleCruise)

exports('ToggleVisibility', function(visible)
    isHudHidden = not visible
    if isHudHidden then
        DisplayRadar(false)
        SendNUIMessage({
            action = "hideAllHud"
        })
    else
        local currentRadarVisible = IsPedInAnyVehicle(PlayerPedId(), true) or minimapManualVisible
        DisplayRadar(currentRadarVisible)
        SendNUIMessage({
            action = "showAllHud"
        })
    end
end)

-- ==========================================================================
-- HILO DEL LIMITADOR Y CRUCERO
-- ==========================================================================
Citizen.CreateThread(function()
    while true do
        Citizen.Wait(5)

        local ped = PlayerPedId()
        local vehicle = GetVehiclePedIsIn(ped, false)
        local isDriver = vehicle ~= 0 and GetPedInVehicleSeat(vehicle, -1) == ped

        if isDriver then
            -- 1. Manejo de la tecla del Limitador (Y / 246 por defecto)
            if IsControlJustReleased(0, 246) then
                ToggleLimiter()
            end

            -- 2. Físicas del Limitador
            if isLimiterActive then
                local limitSpeedMs = currentSpeedLimit / 3.6
                SetVehicleMaxSpeed(vehicle, limitSpeedMs)
            else
                SetVehicleMaxSpeed(vehicle, 999.0)
            end

            -- 3. Físicas del Crucero (Mantiene la velocidad sola)
            if isCruiseActive then
                local actualSpeed = GetEntitySpeed(vehicle)

                -- Sistema Anti-Choques: Si frena (S), frena de mano (Espacio) o choca (pierde > 5m/s de golpe)
                if IsControlPressed(2, 72) or IsControlPressed(2, 76) or (cruiseSpeed - actualSpeed) > 5.0 then
                    isCruiseActive = false
                    QBCore.Functions.Notify("Crucero DESACTIVO", "error", 2500)
                else
                    -- SOLUCIÓN AL EFECTO COCHE VOLADOR:
                    -- Solo empujamos el coche mágicamente si TODAS las ruedas están firmes en el suelo.
                    -- Si pillas un bordillo (como en el vídeo), cortará el motor un milisegundo, 
                    -- la gravedad lo estabilizará, y volverá a empujar sin surfear paredes.
                    if IsVehicleOnAllWheels(vehicle) then
                        SetVehicleForwardSpeed(vehicle, cruiseSpeed)
                    end
                end
            end
        else
            -- Si se baja del coche, se apaga todo por seguridad
            if isLimiterActive then
                isLimiterActive = false
                currentSpeedLimit = 0
                SendLimiterStatus(false)
            end
            if isCruiseActive then
                isCruiseActive = false
                cruiseSpeed = 0
            end
            Citizen.Wait(500)
        end
    end
end)

Citizen.CreateThread(function()
    while true do
        local ped = PlayerPedId()

        -- Solo comprobamos si está en un vehículo
        if IsPedInAnyVehicle(ped, false) then
            Citizen.Wait(5) -- Chequeo rápido en vehículo

            -- Detectar si la tecla 'B' (29) ha sido pulsada *justo ahora*
            if IsControlJustPressed(0, 29) then

                -- 1. Cambiamos el estado del cinturón
                isSeatbeltOn = not isSeatbeltOn

                if isSeatbeltOn then
                    -- Cinturón PUESTO
                    QBCore.Functions.Notify('Cinturón puesto', 'success', 2500)

                    -- 🎯 NUEVO: ENVIAR ESTADO AL HUD
                    SendNUIMessage({
                        action = 'seatbeltStatus',
                        active = true
                    })

                    -- Lógica opcional para la física del cinturón
                    SetPedConfigFlag(ped, 32, true) -- Flag 32 = BF_CAN_FLY_THROUGH_WINDSCREEN
                else
                    -- Cinturón QUITADO
                    QBCore.Functions.Notify('Cinturón quitado', 'error', 2500)

                    -- 🎯 NUEVO: ENVIAR ESTADO AL HUD
                    SendNUIMessage({
                        action = 'seatbeltStatus',
                        active = false
                    })

                    -- Lógica opcional para la física del cinturón
                    SetPedConfigFlag(ped, 32, false)
                end
            end
        else
            -- Si no está en un vehículo (se baja)
            Citizen.Wait(500)

            -- Si estaba puesto y se bajó, enviamos el mensaje de apagado una sola vez.
            if isSeatbeltOn then
                -- 🎯 NUEVO: ENVIAR ESTADO AL HUD (solo si el estado cambia de ON a OFF)
                SendNUIMessage({
                    action = 'seatbeltStatus',
                    active = false
                })
            end

            -- Aseguramos que el cinturón esté "quitado" al salir
            isSeatbeltOn = false
            SetPedConfigFlag(ped, 32, false)
        end
    end
end)
