# TICKET — conversation vocale libre (brief #38, tickets #39/#40/#41)

## Done
- A1 (#39) : `app-macos/CoachHLP/VoxtralRealtime.swift` — décodeur d'événements realtime
  (fixtures testées), client WebSocket Voxtral (`RealtimeTranscribing` + `VoxtralRealtimeClient`,
  PCM 16 kHz mono s16le), capture micro `MicrophoneCapture` (AVAudioEngine + AVAudioConverter),
  endpointing `EndpointDetector` (~1,2 s de silence après parole).
- A2 (#40) : `app-macos/CoachHLP/VoiceConversation.swift` — `VoiceConversationController`
  (boucle listen → endpoint → sendChat → TTS → réécoute, toggle, indicateur
  listening/thinking/speaking), sources `RealtimeUtteranceSource` (clé présente),
  `OnDeviceUtteranceSource` (SFSpeechRecognizer, repli), `FakeUtteranceSource` (tests).
  Toggle + indicateur dans CoachView ; réponses parlées par le pipeline existant
  (SpeechService.isSpeaking exposé pour attendre la fin de la synthèse).
- A3 (#41) : 4 tests unitaires (décodage fixtures, endpointing, boucle avec API fictive,
  boucle avec échec API, toggle états) + 1 test XCUITest du toggle (COACHHLP_FAKE_API=1).
- Vérifié : `python3 scripts/check_static.py` OK ; `xcodebuild test` macOS : 19/19 TEST
  SUCCEEDED ; iPhone 15 : 19 unit + 12 UI TEST SUCCEEDED. Aucun test existant affaibli.

## Next
- BRANCHÉ : PR brouillon ouverte vers main ; commentaires posés sur #39/#40/#41.
- À noter : la forme exacte des trames JSON du serveur realtime (endpoint
  `wss://api.mistral.ai/v1/audio/realtime`, types `transcript.text.delta`/`done`) et l'URL
  exacte restent à confirmer avec la doc/SDK officiels lors d'un essai avec la vraie clé —
  le décodeur est tolérant (delta, done/final, error) et tout est derrière des protocoles
  fakes en test.
