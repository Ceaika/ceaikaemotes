untyped
global function CeaikaEmotes_TagsInit

void function CeaikaEmotes_TagsInit()
{
    // fd owns the only callback slot. leave it alone there
    if(GAMETYPE != FD) SetScoreboardUpdateCallback(CeaikaEmotes_ScoreboardTag)
}

// runs right after stock writes the row so it never flickers
void function CeaikaEmotes_ScoreboardTag(entity player, var rui)
{
    string tag = GetConVarString("em_tag")
    if(tag == "" || !CeaikaEmotes_HasMod(player)) return
    string name = player.GetPlayerNameWithClanTag()
    if(player.HasBadReputation()) name = "* " + name
    RuiSetString(rui, "playerName", tag + " " + name)
}
