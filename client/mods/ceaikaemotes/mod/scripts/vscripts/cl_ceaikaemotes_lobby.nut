untyped
global function CeaikaEmotes_LobbyInit
global function CeaikaEmotes_LobbyLook
global function CeaikaEmotes_SetParty

const asset LOBBY_DEFAULT_PILOT = $"models/humans/pilots/pilot_medium_reaper_m.mdl"
const string LOBBY_IDLE = "pt_menu_main_idle_01"
// u plus 7. side then depth, measured from the camera
const array<float> LOBBY_SIDE = [-27.0, 27.0, -51.0, 51.0, -74.0, 74.0, -96.0]
const array<float> LOBBY_BACK = [30.0, 30.0, 46.0, 46.0, 64.0, 86.0, 82.0]

struct
{
    array<string> party
    bool front = false
    table bodies
    table pilots
    var own = null
    vector ownSpot
    int told = -1
    int pulse = 0
    bool quiet = true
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
    float nextCheck = 0.0
    while(true)
    {
        WaitFrame()
        entity own = clGlobal.initializedMenuModels ? GetMenuPilotBody() : null
        entity player = GetLocalClientPlayer()
        if(Time() >= nextCheck)
        {
            nextCheck = Time()+0.25
            CeaikaEmotes_LobbyParty(own, player)
        }
        if(!IsValid(own) || !IsValid(player)) continue
        string me = CeaikaEmotes_PlayerUID(player)
        CeaikaEmotes_LobbyOwn(own, me)
        foreach(string uid, var entry in file.bodies)
            CeaikaEmotes_LobbyDance(entry, CeaikaEmotes_PeerState(uid, false))
        CeaikaEmotes_LobbyMusic(me)
        // the stop button only shows while this is 1
        int emoting = CeaikaEmotes_IsEmoting() ? 1 : 0
        if(emoting != file.told)
        {
            file.told = emoting
            RunUIScript("CeaikaEmotes_LobbyEmoting", emoting == 1)
        }
    }
}

void function CeaikaEmotes_LobbyParty(entity own, entity player)
{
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
        CeaikaEmotes_LobbyRemove(file.bodies[uid])
        delete file.bodies[uid]
    }
    foreach(string uid, var look in wanted)
        if(!(uid in file.bodies)) CeaikaEmotes_LobbySpawn(uid, expect string(look), own)
}

void function CeaikaEmotes_LobbyRemove(var entry)
{
    CeaikaEmotes_ClearExtras(expect array(entry.extras))
    if(IsValid(entry.body)) entry.body.Destroy()
}

var function CeaikaEmotes_LobbyEntry(entity body, string look, int slot)
{
    return {body = body, look = look, slot = slot, nonce = "", done = "", extras = []}
}

// back to standing around
void function CeaikaEmotes_LobbyRest(var entry)
{
    CeaikaEmotes_ClearExtras(expect array(entry.extras))
    entry.extras = []
    if(entry.nonce == "") return
    entry.nonce = ""
    entity body = expect entity(entry.body)
    if(!IsValid(body)) return
    body.SetPlaybackRate(1.0)
    body.Anim_Play(LOBBY_IDLE)
}

// true while the body is on an emote clip
bool function CeaikaEmotes_LobbyDance(var entry, var state)
{
    entity body = expect entity(entry.body)
    if(!IsValid(body)) return false
    int index = state == null ? -1 : CeaikaEmotes_Index(expect string(state.emote))
    // relay keeps saying a finished one shot till they stop it
    if(index >= 0 && state.nonce == entry.done) index = -1
    if(index < 0)
    {
        CeaikaEmotes_LobbyRest(entry)
        return false
    }
    CeaikaEmoteDef emoteDef = CeaikaEmotes_Catalog()[index]
    bool over = !emoteDef.loops && CeaikaEmotes_PlayTime(emoteDef, state) >= emoteDef.duration
    if(over || (entry.nonce != state.nonce && body.LookupSequence(emoteDef.sequence) < 0))
    {
        entry.done = state.nonce
        CeaikaEmotes_LobbyRest(entry)
        return false
    }
    if(entry.nonce != state.nonce)
    {
        CeaikaEmotes_LobbyRest(entry)
        body.Anim_Play(emoteDef.sequence)
        body.SetPlaybackRate(emoteDef.playbackRate)
        foreach(CeaikaEmoteExtra extra in emoteDef.extras)
            entry.extras.append({prop = null, fx = -1, failed = false, retryAt = 0.0, tries = 0})
        entry.nonce = state.nonce
    }
    float clipTime = CeaikaEmotes_ClipTime(emoteDef, CeaikaEmotes_PlayTime(emoteDef, state))
    // same clock trick as the match dancers
    try
    {
        body.Anim_SetStartTime(Time()-clipTime/emoteDef.playbackRate)
    }
    catch(error)
    {
        body.Anim_Play(emoteDef.sequence)
        body.SetPlaybackRate(emoteDef.playbackRate)
        body.Anim_SetStartTime(Time()-clipTime/emoteDef.playbackRate)
    }
    body.SetCycle(clipTime/emoteDef.duration)
    if(emoteDef.extras.len() > 0)
        CeaikaEmotes_UpdateExtras(body, emoteDef, expect array(entry.extras), clipTime, false)
    return true
}

// where the stock pilot stands, even while its hidden
vector function CeaikaEmotes_LobbySpot(entity own)
{
    entity mover = own.GetParent()
    return IsValid(mover) ? mover.GetOrigin() : own.GetOrigin()
}

// ur own emote. a copy dances and the stock pilot hides
void function CeaikaEmotes_LobbyOwn(entity own, string me)
{
    // only on the main screen. loadout menus need the real pilot
    var state = file.front ? CeaikaEmotes_PeerState(me, true) : null
    if(file.own != null && (state == null || file.own.look != CeaikaEmotes_LobbyLook() || !IsValid(file.own.body)))
    {
        CeaikaEmotes_LobbyRemove(file.own)
        file.own = null
        own.SetLocalOrigin(file.ownSpot)
    }
    if(state == null) return
    if(file.own == null)
    {
        entity body = CreateClientSidePropDynamic(CeaikaEmotes_LobbySpot(own), own.GetAngles(), own.GetModelName())
        body.kv.solid = 0
        body.SetAlive(true)
        SetTeam(body, GetLocalClientPlayer().GetTeam())
        body.SetSkin(own.GetSkin())
        body.SetCamo(own.GetCamo())
        // the mover is what the mouse spins
        entity mover = own.GetParent()
        if(IsValid(mover)) body.SetParent(mover, "", true)
        file.own = CeaikaEmotes_LobbyEntry(body, CeaikaEmotes_LobbyLook(), -1)
        // cant grab the gun ent so all of it goes under the floor
        file.ownSpot = own.GetLocalOrigin()
        own.SetLocalOrigin(file.ownSpot-<0, 0, 4000>)
    }
    if(!CeaikaEmotes_LobbyDance(file.own, state)) CeaikaEmotes_Stop()
}

// one song at a time. urs wins, else whoever started last
void function CeaikaEmotes_LobbyMusic(string me)
{
    string music = ""
    if(GetConVarBool("em_music") && GetConVarInt("em_native_ready") == 1)
    {
        var state = CeaikaEmotes_PeerState(me, true)
        int id = 1
        // ur emote shuts the others up even when it has no song
        if(!CeaikaEmotes_IsEmoting())
        {
            float newest = -1.0
            foreach(string uid, var entry in file.bodies)
            {
                var theirs = CeaikaEmotes_PeerState(uid, false)
                if(theirs == null || entry.nonce != theirs.nonce || !CeaikaEmotes_CarriesMusic(uid, theirs)) continue
                if(expect float(theirs.startedAt) <= newest) continue
                // a silent emote shouldnt steal the turn
                CeaikaEmoteDef emoteDef = CeaikaEmotes_Catalog()[CeaikaEmotes_Index(expect string(theirs.emote))]
                if(emoteDef.track < 0 && emoteDef.introTrack < 0) continue
                newest = expect float(theirs.startedAt)
                state = theirs
                id = 3+expect int(entry.slot)*2
            }
        }
        if(state != null) music = CeaikaEmotes_LobbyVoices(state, id)
    }
    if(music == "" && file.quiet) return
    file.quiet = music == ""
    file.pulse++
    SetConVarString("em_audio_request", music == "" ? "" : file.pulse+":"+music)
}

// loop and intro lines for the dll. centred like ur own
string function CeaikaEmotes_LobbyVoices(var state, int id)
{
    CeaikaEmoteDef emoteDef = CeaikaEmotes_Catalog()[CeaikaEmotes_Index(expect string(state.emote))]
    int tracks = GetConVarInt("em_audio_tracks") > 0 ? GetConVarInt("em_audio_tracks") : 16
    float gain = clamp(GetConVarFloat("em_volume"), 0.0, 1.0)*clamp(GetConVarFloat("sound_volume"), 0.0, 1.0)
    if(gain <= 0.0001) return ""
    float age = max(0.0, Time()-expect float(state.startedAt))
    float musicAge = emoteDef.introTrack >= 0 && emoteDef.musicAfterIntro ? age-emoteDef.introDuration : age-emoteDef.musicDelay
    array<int> voiceTracks = [emoteDef.track, emoteDef.introTrack]
    array<float> voiceAges = [musicAge, age]
    string music = ""
    foreach(int voice, int track in voiceTracks)
    {
        if(track < 0 || track >= tracks || voiceAges[voice] < 0.0) continue
        if(voice == 1 && voiceAges[voice] >= emoteDef.introDuration) continue
        if(music != "") music += ";"
        music += format("%d,%.4f,%.4f,%.4f,%d,%d", id+voice, voiceAges[voice], gain, 0.0, 1, track)
    }
    return music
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
    vector spot = CeaikaEmotes_LobbySpot(own)
    vector away = spot - clGlobal.menuCamera.GetOrigin()
    away = Normalize(<away.x, away.y, 0>)
    vector right = <away.y, -away.x, 0>
    vector angles = own.GetAngles()
    vector origin = spot + right * LOBBY_SIDE[slot] + away * LOBBY_BACK[slot]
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
    file.bodies[uid] <- CeaikaEmotes_LobbyEntry(body, look, slot)
}
