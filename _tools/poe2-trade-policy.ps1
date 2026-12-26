# Temporary release switch shared by the UI and the background worker.
$script:stashTradePaused = $true
function Test-PausedTradeRequest($request) {
    return $script:stashTradePaused -and ($request.Key -match '^(way|tablet|tbase|tmod)\|' -or $request.Kind -in 'tablet','tabletbase','tabletmod','waystone')
}
