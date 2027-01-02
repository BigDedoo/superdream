import simd

extension SpeciesAppearance.Pack {
  var usesBodyMotion: Bool { !usesPackRig && motion == Self.roles }
}

extension BodyClock {
  init(_ event: Encounter, side: Float) {
    // Offset the idle when two of the same species face each other.
    let time = Float(event.tick) / 60 + (side < 0 ? 0.73 : 0)
    guard let beat = event.shot, beat.side == side || !beat.targetsSelf else {
      self.init(time: time)
      return
    }
    // Only the stage moves the feet across the field. The cartridge can hold a
    // loaded pose for several frames, so only impact starts the blow and recoil.
    let status = beat.status
    self.init(time: time, act: Act(
      gesture: beat.move.gesture, mine: beat.side == side, age: beat.performanceAge,
      impact: beat.missed || status ? -1 : beat.impact, gallop: beat.gallop, gait: beat.gait,
      resolve: beat.resolve, ranged: beat.ranged, status: status))
  }
}

extension BattleBeat.Move {
  var gesture: Gesture {
    switch self {
    case .tackle, .beatUp, .quickAttack, .extremeSpeed, .voltTackle, .bounce, .slam, .submission, .takeDown, .thrash, .rage,
      .returnHit, .frustration, .constrict, .struggle, .reversal, .endeavor, .outrage, .doubleEdge, .dive, .waterfall, .flail,
      .facade, .spark, .pursuit, .faintAttack, .bodySlam:
      return .ram
    case .hyperFang, .superFang, .poisonFang, .clamp, .lick, .leechLife, .bite, .crunch:
      return .bite
    case .skullBash, .hornAttack, .hornDrill, .drillPeck, .megahorn, .headbutt, .peck, .furyAttack:
      return .horn
    case .pound, .doubleSlap, .cometPunch, .machPunch, .firePunch, .icePunch, .thunderPunch, .meteorMash, .dynamicPunch,
      .crabhammer, .boneClub, .boneRush, .dizzyPunch, .needleArm, .smellingSalt, .revenge, .superpower, .megaPunch, .counter,
      .strength, .armThrust, .rockSmash, .focusPunch, .fakeOut, .skyUppercut, .shadowPunch:
      return .punch
    case .scratch, .cut, .slash, .metalClaw, .crossChop, .viceGrip, .guillotine, .thief, .covet, .dragonClaw, .falseSwipe,
      .leafBlade, .karateChop, .furyCutter, .knockOff, .brickBreak, .crushClaw, .furySwipes:
      return .slash
    case .blazeKick, .jumpKick, .hiJumpKick, .megaKick, .rollingKick, .tripleKick, .lowKick, .doubleKick:
      return .kick
    case .earthquake, .fissure, .magnitude, .dig, .stomp:
      return .stomp
    case .tailWhip, .vineWhip, .ironTail, .poisonTail:
      return .tail
    case .fly, .wingAttack, .aerialAce, .whirlwind, .gust, .aeroblast, .skyAttack, .airCutter, .razorWind, .silverWind, .steelWing,
      .mirrorMove:
      return .wing
    case .rapidSpin, .flameWheel, .rollout, .iceBall, .wrap, .bind:
      return .spin
    case .stringShot, .mudShot, .hydroCannon, .flamethrower, .fireSpin, .waterSpout, .hydroPump, .solarBeam, .hyperBeam, .iceBeam,
      .sacredFire, .fireBlast, .dragonBreath, .powderSnow, .icyWind, .heatWave, .overheat, .smokescreen, .bulletSeed, .waterGun,
      .ember, .smog, .sludge, .dragonRage, .bubble, .octazooka, .acid, .bubbleBeam, .toxic, .sludgeBomb, .spitUp, .psybeam, .mist,
      .haze, .waterSport, .auroraBeam, .triAttack, .signalBeam, .poisonGas:
      return .breath
    case .payDay, .present, .eggBomb, .rockThrow, .barrage, .bonemerang, .rockBlast, .seismicToss, .sandAttack, .leechSeed,
      .spikes, .swift, .shadowBall, .weatherBall, .waterPulse, .icicleSpear, .vitalThrow, .mudSlap, .twineedle, .pinMissile,
      .spikeCannon, .poisonSting, .razorLeaf, .magicalLeaf, .trick, .snatch, .mistBall, .batonPass, .helpingHand, .zapCannon,
      .spiderWeb:
      return .hurl
    case .absorb, .sweetScent, .rockTomb, .sandTomb, .stunSpore, .mudSport, .twister, .thunder, .shockWave, .muddyWater,
      .sheerCold, .hail, .surf, .metronome, .assist, .naturePower, .blizzard, .sunnyDay, .kinesis, .nightmare, .spite, .psychic,
      .futureSight, .nightShade, .dreamEater, .doomDesire, .poisonPowder, .sleepPowder, .spore, .rockSlide, .sandstorm,
      .ancientPower, .megaDrain, .gigaDrain, .eruption, .cottonSpore, .thunderbolt, .thunderWave, .thunderShock, .confusion,
      .willOWisp, .whirlpool, .explosion, .selfDestruct, .flash, .blastBurn, .frenzyPlant, .healBell, .painSplit, .skillSwap,
      .psychoBoost, .psywave, .lusterPurge, .extrasensory, .wish, .destinyBond, .grudge, .imprison, .aromatherapy, .hiddenPower,
      .secretPower, .memento:
      return .summon
    case .growl, .howl, .uproar, .perishSong, .astonish, .yawn, .sonicBoom, .supersonic, .screech, .roar, .snore, .sleepTalk,
      .sing, .grassWhistle, .hyperVoice, .metalSound:
      return .roar
    case .leer, .glare, .scaryFace, .meanLook, .tickle, .confuseRay, .hypnosis, .attract, .lovelyKiss, .sweetKiss, .charm,
      .fakeTears, .taunt, .swagger, .encore, .torment, .flatter, .curse, .mimic, .sketch, .rolePlay, .disable, .mindReader,
      .foresight, .lockOn, .odorSleuth:
      return .glare
    case .defenseCurl, .harden, .block, .rest, .substitute, .lightScreen, .reflect, .protect, .bide, .detect, .endure, .mirrorCoat,
      .safeguard, .magicCoat, .barrier, .withdraw, .acidArmor, .ironDefense, .minimize, .camouflage:
      return .guarding
    case .recover, .calmMind, .meditate, .cosmicPower, .amnesia, .bulkUp, .focusEnergy, .agility, .charge, .refresh, .transform,
      .morningSun, .moonlight, .stockpile, .swallow, .sharpen, .softboiled, .milkDrink, .slackOff, .teleport, .conversion,
      .conversion2, .psychUp, .recycle, .bellyDrum, .tailGlow, .growth, .ingrain, .synthesis:
      return .boost
    case .featherDance, .dragonDance, .swordsDance, .rainDance, .doubleTeam, .petalDance, .splash, .followMe, .teeterDance:
      return .dance
    }
  }
}
