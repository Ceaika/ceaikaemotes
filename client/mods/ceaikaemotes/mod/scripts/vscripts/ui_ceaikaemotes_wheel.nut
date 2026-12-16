global function CeaikaEmotes_AddMenu
global function CeaikaEmotes_Settings
global function CeaikaEmotes_OpenWheel
global function CeaikaEmotes_CloseWheel
global function CeaikaEmotes_LobbyEmoting
struct
{
    var menu
    int page = 0
    int selected = -1
    int holdKey = -1
    int generation = 0
    array<var> labels
    array<var> hits
    bool lobbyFront = false
    bool lobbyEmoting = false
    bool footerStale = false
} file
void function CeaikaEmotes_AddMenu()
{
    AddMenu("CeaikaEmoteWheel", $"resource/ui/menus/ceaikaemotes.menu", CeaikaEmotes_InitWheel)
}
void function CeaikaEmotes_Settings()
{
    thread CeaikaEmotes_PartyLoop()
    // wheel key does nothing in menus so the lobby gets buttons
    var lobby = GetMenu("LobbyMenu")
    AddMenuFooterOption(lobby, BUTTON_Y, PrependControllerPrompts(BUTTON_Y, "Emote"), "Emote", CeaikaEmotes_LobbyWheel, CeaikaEmotes_LobbyReady)
    AddMenuFooterOption(lobby, BUTTON_SHOULDER_LEFT, "%[L_SHOULDER|]% Stop emote", "Stop emote", CeaikaEmotes_LobbyStop, CeaikaEmotes_LobbyBusy)
    ModSettings_AddModTitle("ceaikaemotes")
    ModSettings_AddModCategory("Emote wheel controls")
    ModSettings_AddSetting("em_wheel_bind", "Hold to open emote wheel (type a key, e.g. B)")
    ModSettings_AddEnumSetting("em_wheel_pad", "Hold controller emote wheel", ["Unbound", "D-pad Down"])
    ModSettings_AddEnumSetting("em_traversal", "Traversal emote movement", ["Stationary", "Traversal"])
    ModSettings_AddModCategory("Join another dancer")
    ModSettings_AddSetting("em_sync_bind", "Hold to sync or join (type a key, e.g. H)")
    ModSettings_AddModCategory("While emoting")
    ModSettings_AddSetting("em_freelook_bind", "Hold to look around while emoting (e.g. SHIFT)")
    ModSettings_AddEnumSetting("em_freelook_invert", "Invert up/down while looking around", ["Off", "On"])
    ModSettings_AddModCategory("Emote music")
    ModSettings_AddEnumSetting("em_music", "Emote music", ["Off", "On"])
    ModSettings_AddSliderSetting("em_volume", "Emote music volume", 0.0, 1.0, 0.05)
    ModSettings_AddModCategory("Online emotes")
    ModSettings_AddEnumSetting("em_enabled", "Online emotes", ["Off", "On"])
    ModSettings_AddEnumSetting("em_lobby", "Show party members in the lobby", ["Off", "On"])
    ModSettings_AddSetting("em_tag", "Scoreboard tag for players with ceaikaemotes (empty for none)")
}
// client vm cant read the party. hand it over once a second
void function CeaikaEmotes_PartyLoop()
{
    int tick = 0
    while(true)
    {
        wait 0.1
        // has to run from here. called off the client vm it errors
        if(file.footerStale)
        {
            file.footerStale = false
            UpdateFooterOptions()
        }
        CeaikaEmotes_LobbyKey()
        if(++tick%10 != 0) continue
        if(!IsLobby() || !IsFullyConnected() || !CanRunClientScript()) continue
        string uids = ""
        foreach(member in GetParty().members) uids += member.uid+","
        var top = uiGlobal.activeMenu
        // wheel on top of the lobby still counts as the lobby
        if(top != file.menu) file.lobbyFront = top == GetMenu("LobbyMenu") || top == GetMenu("PrivateLobbyMenu")
        RunClientScript("CeaikaEmotes_SetParty", uids, file.lobbyFront)
    }
}
// hold the wheel key on the lobby screen, same as in a match
void function CeaikaEmotes_LobbyKey()
{
    var lobby = GetMenu("LobbyMenu")
    if(uiGlobal.activeMenu != lobby || !CeaikaEmotes_LobbyReady()) return
    int key = CeaikaEmotes_KeyCode(GetConVarString("em_wheel_bind"))
    if(key < 0 || !InputIsButtonDown(key)) return
    // typing b in chat shouldnt pop the wheel
    if(Hud_IsFocused(Hud_GetChild(Hud_GetChild(lobby, "ChatRoomPanel"), "ChatRoom"))) return
    CeaikaEmotes_OpenWheel(key)
}
bool function CeaikaEmotes_LobbyReady()
{
    return IsLobby() && CanRunClientScript()
}
bool function CeaikaEmotes_LobbyBusy()
{
    return file.lobbyEmoting && CeaikaEmotes_LobbyReady()
}
void function CeaikaEmotes_LobbyWheel(var button)
{
    CeaikaEmotes_OpenWheel()
}
void function CeaikaEmotes_LobbyStop(var button)
{
    if(CanRunClientScript()) RunClientScript("CeaikaEmotes_Stop")
}
// client says when ur emote starts and ends
void function CeaikaEmotes_LobbyEmoting(bool emoting)
{
    file.lobbyEmoting = emoting
    file.footerStale = true
}
int function CeaikaEmotes_Sector(float x, float y)
{
    if ( x*x+y*y < 0.15) return -1
    float angle = atan2(y, x)+1.570796327+0.392699082
    if ( angle < 0.0) angle += 6.283185307
    return int(angle/0.785398163)%8
}
void function CeaikaEmotes_InitWheel()
{
    file.menu = GetMenu("CeaikaEmoteWheel")
    for ( int i = 0; i<8; i++) file.labels.append(Hud_GetChild(file.menu, "Emote"+i))
    for ( int i = 0; i<576; i++)
    {
        var hit = Hud_GetChild(file.menu, "Hit"+i)
        file.hits.append(hit)
        Hud_SetText(hit, "")
        Hud_SetAlpha(hit, 0)
        int slot = CeaikaEmotes_Sector((float(i%24)+0.5-12.0)/12.0, (float(i/24)+0.5-12.0)/12.0)
        AddButtonEventHandler(hit, UIE_GET_FOCUS, void function(var b) : (slot)
        {
            CeaikaEmotes_Hover(slot)
        })
        AddButtonEventHandler(hit, UIE_CLICK, void function(var b)
        {
            if (file.holdKey < 0) CeaikaEmotes_Choose()
        })
    }
    AddMenuEventHandler(file.menu, eUIEvent.MENU_OPEN, CeaikaEmotes_DrawWheel)
    AddMenuEventHandler(file.menu, eUIEvent.MENU_CLOSE, CeaikaEmotes_Closed)
    AddCallback_InputEvent(InputEventType.IE_AnalogValueChanged, CeaikaEmotes_ScrollWheel)
    Hud_Hide(Hud_GetChild(file.menu, "Hint"))
    var ring = Hud_GetRui(Hud_GetChild(file.menu, "Ring"))
    RuiSetImage(ring, "basicImage", $"rui/ceaika_emotes/ring")
    RuiSetFloat3(ring, "basicImageColor", <1, 1, 1>)
    RuiSetFloat(ring, "basicImageAlpha", 1.0)
    var highlight = Hud_GetRui(Hud_GetChild(file.menu, "Highlight"))
    RuiSetFloat3(highlight, "basicImageColor", <0.08, 0.55, 1.0>)
    RuiSetFloat(highlight, "basicImageAlpha", 0.0)
}
void function CeaikaEmotes_OpenWheel(int holdKey = -1)
{
    if ( !CanRunClientScript() || CeaikaEmotes_Listed().len() == 0) return
    if ( GetTopNonDialogMenu() == file.menu) return
    // reopen on the page u left it on
    if ( file.page >= (CeaikaEmotes_Listed().len()+7)/8) file.page = 0
    file.holdKey = holdKey
    file.selected = -1
    AdvanceMenu(file.menu)
    file.generation++
    thread CeaikaEmotes_Hold(file.generation)
    print("[EmoteRelay] radial wheel opened with "+CeaikaEmotes_Listed().len()+" names")
}
void function CeaikaEmotes_CloseWheel()
{
    if ( GetTopNonDialogMenu() == file.menu) CloseActiveMenu()
}
void function CeaikaEmotes_Closed()
{
    file.generation++
    if ( CanRunClientScript()) RunClientScript("CeaikaEmotes_WheelClosed")
}

void function CeaikaEmotes_ScrollWheel(int eventType, int tick, int input, int value, int delta)
{
    if(GetActiveMenu() != file.menu || input != AnalogCode.MOUSE_WHEEL || delta == 0) return
    CeaikaEmotes_ChangePage(delta > 0 ? -1 : 1)
}

void function CeaikaEmotes_ChangePage(int direction)
{
    int pages = (CeaikaEmotes_Listed().len()+7)/8
    if(pages < 2) return
    file.page = (file.page+pages+direction)%pages
    file.selected = -1
    CeaikaEmotes_DrawWheel()
}
void function CeaikaEmotes_Hold(int generation)
{
    bool previousQ = false
    bool previousE = false
    WaitFrame()
    while ( generation == file.generation && GetTopNonDialogMenu() == file.menu)
    {
        if ( file.holdKey >= 0 && !InputIsButtonDown(file.holdKey))
        {
            CeaikaEmotes_Choose()
            return
        }
        bool q = InputIsButtonDown(KEY_Q)
        bool e = InputIsButtonDown(KEY_E)
        if ((q && !previousQ) || (e && !previousE))
        {
            CeaikaEmotes_ChangePage(q ? -1 : 1)
        }
        previousQ = q
        previousE = e
        float stickX = InputGetAxis(ANALOG_RIGHT_X)
        float stickY = InputGetAxis(ANALOG_RIGHT_Y)
        if ( stickX*stickX+stickY*stickY > 0.15) CeaikaEmotes_Hover(CeaikaEmotes_Sector(stickX, stickY))
        WaitFrame()
    }
}
void function CeaikaEmotes_DrawWheel()
{
    float width = float(Hud_GetWidth(file.menu))
    float height = float(Hud_GetHeight(file.menu))
    float size = min(width*0.66, height*0.74)
    float left = (width-size)*0.5
    float top = (height-size)*0.5
    foreach ( string name in ["Ring", "Highlight"])
    {
        var panel = Hud_GetChild(file.menu, name)
        Hud_SetText(panel, "")
        Hud_SetSize(panel, int(size), int(size))
        Hud_SetPos(panel, int(left), int(top))
    }
    for (int i = 0; i<576; i++)
    {
        float x = left+size*float(i%24)/24.0
        float y = top+size*float(i/24)/24.0
        Hud_SetPos(file.hits[i], int(x), int(y))
        Hud_SetSize(file.hits[i], int(size/24.0)+1, int(size/24.0)+1)
    }
    for (int i = 0; i<8; i++)
    {
        int index = file.page*8+i
        float angle = -1.570796327+float(i)*0.785398163
        var label = file.labels[i]
        Hud_SetPos(label, int(width*0.5+cos(angle)*size*0.34-Hud_GetWidth(label)*0.5), int(height*0.5+sin(angle)*size*0.34-Hud_GetHeight(label)*0.5))
        Hud_SetEnabled(label, true)
        Hud_SetColor(label, 255, 255, 255, 255)
        Hud_SetText(label, index<CeaikaEmotes_Listed().len() ? CeaikaEmotes_Listed()[index].title : "")
    }
    foreach(string name in ["Selected", "Page"])
    {
        var label = Hud_GetChild(file.menu, name)
        Hud_SetEnabled(label, true)
        Hud_SetColor(label, 255, 255, 255, 255)
    }
    Hud_SetText(Hud_GetChild(file.menu, "Title"), "EMOTES")
    Hud_SetText(Hud_GetChild(file.menu, "Page"), (file.page+1)+" / "+((CeaikaEmotes_Listed().len()+7)/8))
    Hud_Hide(Hud_GetChild(file.menu, "Hint"))
    CeaikaEmotes_Hover(-1)
}
void function CeaikaEmotes_Hover(int slot)
{
    if ( GetTopNonDialogMenu() != file.menu) return
    file.selected = slot >= 0 && file.page*8+slot<CeaikaEmotes_Listed().len() ? slot : -1
    var highlight = Hud_GetRui(Hud_GetChild(file.menu, "Highlight"))
    RuiSetFloat(highlight, "basicImageAlpha", file.selected >= 0 ? 1.0 : 0.0)
    array<asset> sectors = [$"rui/ceaika_emotes/sector_0", $"rui/ceaika_emotes/sector_1", $"rui/ceaika_emotes/sector_2", $"rui/ceaika_emotes/sector_3", $"rui/ceaika_emotes/sector_4", $"rui/ceaika_emotes/sector_5", $"rui/ceaika_emotes/sector_6", $"rui/ceaika_emotes/sector_7"]
    if ( file.selected >= 0) RuiSetImage(highlight, "basicImage", sectors[file.selected])
    Hud_SetText(Hud_GetChild(file.menu, "Selected"), file.selected >= 0 ? CeaikaEmotes_Listed()[file.page*8+file.selected].title : "EMOTES")
}
void function CeaikaEmotes_Choose()
{
    int index = file.selected<0 ? -1 : file.page*8+file.selected
    CeaikaEmotes_CloseWheel()
    if ( index >= 0 && index<CeaikaEmotes_Listed().len() && CanRunClientScript())
    RunClientScript("CeaikaEmotes_Select", CeaikaEmotes_Listed()[index].id)
}

