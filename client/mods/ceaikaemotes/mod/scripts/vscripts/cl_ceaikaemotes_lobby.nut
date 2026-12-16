untyped
global function CeaikaEmotes_LobbyInit
global function CeaikaEmotes_LobbyLook
global function CeaikaEmotes_SetParty

const asset LOBBY_DEFAULT_PILOT = $"models/humans/pilots/pilot_medium_reaper_m.mdl"
const string LOBBY_IDLE = "pt_menu_main_idle_01"
// u plus 7. side then depth, measured from the camera
const array<float> LOBBY_SIDE = [-27.0, 27.0, -51.0, 51.0, -74.0, 74.0, -96.0]
const array<float> LOBBY_BACK = [30.0, 30.0, 46.0, 46.0, 64.0, 64.0, 82.0]

struct
{
    array<string> party
    bool front = false
    table bodies
    table pilots
} file

void function CeaikaEmotes_LobbyInit()
{
    if(!IsLobby()) return
    // only models the mod already knows. anything else isnt precached
    foreach(asset native, asset model in CeaikaEmotes_Models())
    {
        string name = CeaikaEmotes_AssetName(native)
        if(name.find("/pilots/") != null) file.pilots[name] <- native
    }
    AddCallback_EntitiesDidLoad(void function()
    {
        thread CeaikaEmotes_LobbyLoop()
    })
}

// assets print as $"path". fuck knows why theres no getter
string function CeaikaEmotes_AssetName(asset model)
{
    string text = string(model)
    return text.slice(2, text.len()-1).tolower()
}

// what the relay tells the others to draw for us
string function CeaikaEmotes_LobbyLook()
{
    if(!IsLobby() || !clGlobal.initializedMenuModels) return ""
    entity body = GetMenuPilotBody()
    if(!IsValid(body)) return ""
    int camo = clGlobal.currentMenuPilotModels.camoIndex
    return CeaikaEmotes_AssetName(body.GetModelName())+"|"+(camo > 0 ? camo : 0)
}

// ui tells us who is in the party. client cant ask
void function CeaikaEmotes_SetParty(string uids, bool front)
{
    file.party = split(uids, ",")
    file.front = front
}

void function CeaikaEmotes_LobbyLoop()
{
    while(true)
    {
        wait 0.25
        entity own = clGlobal.initializedMenuModels ? GetMenuPilotBody() : null
        entity player = GetLocalClientPlayer()
        table wanted
        if(IsValid(own) && IsValid(player) && file.front && GetConVarBool("em_lobby"))
        {
            string me = CeaikaEmotes_PlayerUID(player)
            foreach(string uid in file.party)
            {
                if(uid == me || uid == "" || wanted.len() >= LOBBY_SIDE.len()) continue
                // no mod, no body. they couldnt see us back anyway
                if(!CeaikaEmotes_UidHasMod(uid)) continue
                wanted[uid] <- CeaikaEmotes_PeerLook(uid)
            }
        }
        array<string> gone
        foreach(string uid, var entry in file.bodies)
            if(!(uid in wanted) || wanted[uid] != entry.look) gone.append(uid)
        foreach(string uid in gone)
        {
            if(IsValid(file.bodies[uid].body)) file.bodies[uid].body.Destroy()
            delete file.bodies[uid]
        }
        foreach(string uid, var look in wanted)
            if(!(uid in file.bodies)) CeaikaEmotes_LobbySpawn(uid, expect string(look), own)
    }
}

void function CeaikaEmotes_LobbySpawn(string uid, string look, entity own)
{
    asset model = LOBBY_DEFAULT_PILOT
    int camo = 0
    array<string> parts = split(look, "|")
    if(parts.len() == 2 && parts[0] in file.pilots)
    {
        model = expect asset(file.pilots[parts[0]])
        camo = parts[1].tointeger()
    }
    table used
    foreach(string other, var entry in file.bodies) used[entry.slot] <- true
    int slot = 0
    while(slot in used) slot++
    // rows square to the camera or one side runs off screen
    vector away = own.GetOrigin() - clGlobal.menuCamera.GetOrigin()
    away = Normalize(<away.x, away.y, 0>)
    vector right = <away.y, -away.x, 0>
    vector angles = own.GetAngles()
    vector origin = own.GetOrigin() + right * LOBBY_SIDE[slot] + away * LOBBY_BACK[slot]
    entity body = CreateClientSidePropDynamic(origin, angles, model)
    body.kv.solid = 0
    // 7 pilots shading each other looked like a cave
    body.kv.disableshadows = 1
    body.SetAlive(true)
    // helmet and suit lights only come on with a team
    SetTeam(body, GetLocalClientPlayer().GetTeam())
    if(camo > 0)
    {
        body.SetSkin(PILOT_SKIN_INDEX_CAMO)
        body.SetCamo(camo)
    }
    body.Anim_Play(LOBBY_IDLE)
    file.bodies[uid] <- {body = body, look = look, slot = slot}
}
