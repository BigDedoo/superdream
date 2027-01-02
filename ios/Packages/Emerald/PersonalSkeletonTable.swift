extension PersonalSkeleton {
  static func table(_ national: Int) -> [PersonalSkeleton] {
    switch national {
    case 1...130: return first
    case 131...210: return second
    case 211...285: return third
    case 286...330: return fourth
    case 331...386: return fifth
    default: return []
    }
  }

  // 1 to 130
  static let first: [PersonalSkeleton] = [
    .init(35, 1386, 1.0050, 1.2279, """
      Body - 0 32 15; Chest Body 0 44 14; Head Chest 0 62 15 0 83 16
      *Ear Head 24 74 16 42 89 13; *Arm Chest 29 49 23 43 57 37
      *Thigh Body 19 22 17; *Foot Thigh 20 8 19 23 4 25
      Tail1 Body 0 31 -4 1 24 -28; Tail2 Tail1 1 24 -28 6 49 -32
      """),
    .init(41, 4231, 0.9016, 0.8874, """
      Body - 0 55 -14; Chest Body 0 65 -14; Head Chest 0 76 -9 0 83 0
      *Ear Head 9 84 1 19 98 9; *Wing1 Chest 12 74 -17; *Wing2 Wing1 28 68 -14 40 22 0
      *Tail Body 10 53 -24 23 26 -49
      """),
    .init(42, 1124, 2.3733, 0.3089, """
      Body - 0 24 0; Chest Body 0 34 0; Head Chest 0 46 3 0 54 12
      *Wing1 Chest 6 40 0; *Wing2 Wing1 17 61 0 41 91 0
      *Thigh Body 5 13 8; *Foot Thigh 10 4 8 11 2 12
      """),
    .init(60, 900, 0.8793, 1.9543, """
      Body - 0 27 26; Chest Body 0 42 26; Head Chest 0 65 29 0 86 31
      *Thigh Body 22 22 23; *Foot Thigh 26 8 25 36 4 36
      Tail1 Body 0 22 9; Tail2 Tail1 0 22 -6 0 22 -43
      """),
    .init(77, 9709, 0.3152, 1.1226, """
      Body - 0 46 -6; Chest Body 0 47 17; Neck Chest 0 54 28; Head Neck 0 73 32 0 75 43
      *Ear Head 13 83 30 21 91 33; Crest Neck 0 66 23 0 90 18
      *Thigh Body 22 46 -5; *Knee Thigh 25 21 -16; *Foot Knee 27 7 -15 30 2 -12
      *FrontHip Chest 28 47 28; *FrontKnee FrontHip 34 21 25; *FrontFoot FrontKnee 37 6 27 40 2 30
      Tail1 Body 0 52 -11; Tail2 Tail1 0 62 -22; Tail3 Tail2 0 70 -34 0 79 -45
      """),
    .init(81, 11732, 2.1495, 0.9302, """
      Body - 0 43 -4; Chest Body 0 48 -4 0 68 -5
      *Arm Chest 21 40 0 41 40 0; Crest Chest 0 84 -4 0 98 -4
      """),
    .init(82, 7143, 1.2694, 0.4525, """
      Body - 0 49 -6; Chest Body 0 59 -5; Head Chest 0 67 -4 0 73 7
      LArm Body 12 50 -11 18 42 -12; RArm Body -12 50 -11 -17 42 -13
      *Hand Arm 28 49 -10 44 54 -9; *Crest Head 10 75 13 24 90 16; *Ear Arm 11 31 16 6 9 29
      """),
    .init(90, 4779, 1.3581, 1.9198, """
      Body - 0 37 -9; Chest Body 0 47 -7 0 47 10
      Head Chest 0 52 -34 0 75 -5; Jaw Chest 0 48 -34 0 26 -6; Crest Jaw 0 27 14 0 21 40
      """),
    .init(92, 18421, 1.0843, 1.0950, """
      Body - 0 33 0; Chest Body 0 45 4; Head Chest 0 55 6 0 56 24
      LCrest Head 21 64 5 18 91 0; RCrest Head -24 60 -6 -35 76 1
      LEar Chest 22 32 23 40 27 32; REar Chest -20 29 16 -30 16 26
      """),
    .init(93, 8438, 1.0081, 1.0281, """
      Body - 0 23 -18; Chest Body 0 40 0; Head Chest 0 53 5 0 73 9
      Jaw Head 0 47 5 0 36 15; *Ear Head 23 72 -4 41 93 -19
      *Hand Chest 31 21 30 31 10 43; Tail1 Body 0 19 -23 0 6 -44
      """),
    .init(95, 6151, 1.2055, 0.8397, """
      Body - 7 28 37 5 36 35; Back1 Body 6 40 37; Back2 Back1 4 57 37; Back3 Back2 0 72 26
      Back4 Back3 -4 80 7; Back5 Back4 -9 86 -12; Neck Back5 -20 81 -26
      Head Neck -30 72 -32 -40 61 -33; Crest Head -36 79 -32 -36 96 -32
      Tail1 Body 13 14 29; Tail2 Tail1 22 8 21; Tail3 Tail2 31 8 6; Tail4 Tail3 39 8 -11 44 7 -40
      """),
    .init(96, 5719, 1.3920, 0.6962, """
      Body - 0 31 -4; Chest Body 0 50 -8; Head Chest 0 68 -5 0 83 4
      *Ear Head 11 88 -6 18 98 -8; Crest Head 0 84 19 0 68 44
      *Arm Chest 20 61 -6; *Elbow Arm 32 60 -5; *Hand Elbow 41 59 -4 48 59 0
      *Thigh Body 15 26 -8; *Knee Thigh 17 15 -3; *Foot Knee 18 6 -5 19 3 14
      """),
    .init(98, 7499, 1.4111, 0.4814, """
      Body - 0 21 -12; Chest Body 0 32 -9 0 43 -5
      *Arm Chest 20 32 4; *Elbow Arm 32 36 13; *Hand Elbow 33 53 15 36 80 14
      *Thigh Body 17 16 -20; *Knee Thigh 33 25 -17; *Foot Knee 40 6 -14 46 2 -10
      *FrontHip Chest 17 17 2; *FrontKnee FrontHip 33 25 3; *FrontFoot FrontKnee 40 6 7 47 2 12
      """),
    .init(99, 7482, 1.2428, 0.5645, """
      Body - 0 17 -16; Chest Body 0 26 -7 0 32 3
      LArm Chest 18 21 2; LElbow LArm 29 28 20; LHand LElbow 31 44 26 37 78 30
      RArm Chest -18 22 1; RElbow RArm -28 26 15; RHand RElbow -30 40 25 -32 59 27
      *Thigh Body 15 14 -25; *Knee Thigh 28 18 -30; *Foot Knee 41 5 -40 47 2 -46
      *FrontHip Chest 17 13 -7; *FrontKnee FrontHip 28 18 0; *FrontFoot FrontKnee 41 5 11 47 2 16
      """),
    .init(101, 3128, 0.9986, 0.9991, """
      Body - 0 48 0; Chest Body 0 50 0 0 72 0
      """),
    .init(102, 5374, 2.4894, 2.5915, """
      Body - 4 16 0; Chest Body 4 22 0 4 75 0
      Head1 Body -33 15 2 -33 76 2; Head2 Body -16 16 -31 -16 76 -31
      Head3 Body 33 15 -35 33 73 -35; Head4 Body 32 14 19 32 76 19; Head5 Body -7 16 35 -7 76 35
      """),
    .init(106, 6147, 1.6012, 0.4134, """
      Body - 0 47 -8; Chest Body 0 64 -6; Head Chest 0 79 -5 0 92 -4
      *Arm Chest 10 79 -4; *Elbow Arm 22 79 -4; *Hand Elbow 39 79 -3 48 79 -3
      *Thigh Body 6 45 -6; *Knee Thigh 6 26 -3; *Foot Knee 6 8 -6 6 3 27
      """),
    .init(108, 7574, 1.1594, 2.0634, """
      Body - 0 27 0; Chest Body 0 49 1; Head Chest 0 67 5 0 84 8
      Jaw Head 0 71 8 0 72 40; *Arm Chest 19 62 3; *Hand Arm 35 62 3 46 60 4
      *Thigh Body 20 28 0; *Knee Thigh 23 15 2; *Foot Knee 24 5 1 25 2 7
      Tail1 Body 0 18 -8; Tail2 Tail1 0 40 -17; Tail3 Tail2 0 61 -26; Tail4 Tail3 0 46 -36 0 17 -47
      """),
    .init(109, 20782, 1.1174, 0.5401, """
      Body - 2 44 0; Chest Body 2 52 0; Head Chest 2 58 2 2 65 15
      LCrest Chest 19 68 4 28 80 3; RCrest Chest -14 71 -7 -31 87 -10
      LEar Body 17 30 -1 35 11 3; REar Body -21 38 26 -40 27 32
      """),
    .init(110, 115236, 1.0666, 0.6141, """
      Body - -10 39 0; Chest Body -10 45 0; Head Chest -10 49 0 -10 58 18
      Head2 Chest 12 53 -8 26 60 -6; Crest Head -25 68 22 -35 89 25
      Crest2 Head2 34 71 -18 42 82 -31; Crest3 Body 13 27 -32 21 25 -38
      """),
    .init(111, 7256, 0.9980, 1.5437, """
      Body - 0 40 -28; Chest Body 0 45 -4; Neck Chest 0 50 8; Head Neck 0 44 16 0 21 36
      Jaw Head 0 28 14 0 11 29; *Ear Head 15 53 11 23 66 10
      *Thigh Body 26 36 -32; *Knee Thigh 29 19 -37; *Foot Knee 30 7 -35 32 3 -27
      *FrontHip Chest 29 40 2; *FrontKnee FrontHip 30 20 5; *FrontFoot FrontKnee 30 7 4 32 3 11
      """),
    .init(113, 4748, 1.2107, 1.3856, """
      Body - 0 27 6; Chest Body 0 48 8; Head Chest 0 68 9 0 86 8
      *Ear Head 21 82 12 43 70 21; *Arm Chest 17 56 29 24 58 41
      *Thigh Body 16 12 6; *Foot Thigh 20 5 4 28 3 13; Tail1 Body 0 14 -14 0 15 -43
      """),
    .init(114, 7005, 1.0409, 0.9721, """
      Body - 0 31 0; Chest Body 0 45 0; Head Chest 0 57 1 0 70 5
      *Thigh Body 20 24 2; *Knee Thigh 20 15 4; *Foot Knee 20 8 3 20 4 24
      *Crest Head 21 76 8 34 87 17
      """),
    .init(116, 4566, 0.7551, 0.8882, """
      Body - 0 32 -6; Chest Body 0 47 -5; Neck Chest 0 60 -4; Head Neck 0 69 3 0 80 30
      Crest Chest 0 52 -17 0 60 -41; Tail1 Body 0 21 -3; Tail2 Tail1 0 8 11 0 12 30
      """),
    .init(117, 7273, 1.0440, 0.9210, """
      Body - 0 38 2; Chest Body 0 49 5; Neck Chest 0 58 8; Head Neck 0 67 9 0 72 33
      *Crest Chest 11 54 -2 39 59 -36; *Ear Head 12 77 -3 33 94 -16
      Tail1 Body 0 29 -6; Tail2 Tail1 0 12 -3 0 10 16
      """),
    .init(118, 5339, 2.0166, 2.4193, """
      Body - 0 41 25; Chest Body 0 48 32; Head Chest 0 46 38 0 46 46
      *Crest Chest 17 52 26 40 51 24; Crest Body 0 70 22 0 89 19
      Tail1 Body 0 44 10; Tail2 Tail1 0 53 -4; Tail3 Tail2 0 65 -15 0 75 -38
      """),
    .init(119, 5702, 0.9573, 1.3896, """
      Body - 0 48 4; Chest Body 0 50 15; Head Chest 0 53 28 0 52 42
      *Crest Chest 22 44 10 41 34 17; Crest Body 0 79 4 0 94 18
      Tail1 Body 0 49 -18; Tail2 Tail1 0 49 -29 0 55 -44
      """),
    .init(124, 7153, 1.7311, 0.9463, """
      Body - 0 23 0; Chest Body 0 37 1; Head Chest 0 59 2 0 80 8
      *Arm Chest 15 52 1; *Elbow Arm 26 52 1; *Hand Elbow 36 52 1 47 53 2
      *Crest Head 12 80 1 17 41 -8
      """),
    .init(125, 6588, 1.7773, 0.9775, """
      Body - 0 27 26; Chest Body 0 46 27; Head Chest 0 60 28 0 72 35
      *Ear Head 6 77 30 10 86 32; *Arm Chest 9 57 26; *Elbow Arm 22 57 25; *Hand Elbow 39 57 25 47 57 25
      *Thigh Body 6 22 25; *Knee Thigh 6 13 27; *Foot Knee 7 5 24 7 3 42
      Tail1 Body 0 25 9; Tail2 Tail1 0 25 -9; Tail3 Tail2 0 25 -29 0 25 -47
      """),
    .init(126, 9534, 1.0263, 0.8087, """
      Body - 0 42 21; Chest Body 0 55 25; Head Chest 0 71 27 0 83 35
      Jaw Head 0 75 31 0 71 44; *Ear Head 7 86 24 10 97 14
      *Arm Chest 13 65 26; *Elbow Arm 26 65 26; *Hand Elbow 39 65 26 47 63 26
      *Thigh Body 14 44 22; *Knee Thigh 15 35 27; *Foot Knee 15 26 25 16 22 41
      Tail1 Body 0 37 10; Tail2 Tail1 0 26 -6; Tail3 Tail2 0 13 -25 0 18 -37
      """),
    .init(128, 1434, 0.5043, 1.3632, """
      Body - 0 46 -6; Chest Body 0 48 13; Neck Chest 0 54 28; Head Neck 0 52 39 0 44 46
      *Ear Head 17 54 42 34 57 40
      *Thigh Body 20 39 -8; *Knee Thigh 23 19 -14; *Foot Knee 24 5 -12 26 2 -9
      *FrontHip Chest 26 41 21; *FrontKnee FrontHip 25 20 21; *FrontFoot FrontKnee 26 5 23 27 2 25
      Tail1 Body 0 52 -13; Tail2 Tail1 5 59 -28 11 90 -48
      LTail Body 2 54 -14 37 83 -30; RTail Body -2 54 -14 -29 82 -37
      """),
  ]

  // 131 to 210
  static let second: [PersonalSkeleton] = [
    .init(131, 27455, 1.2943, 1.2381, """
      Body - 0 28 -10; Chest Body 0 30 15; Neck1 Chest 0 42 28; Neck2 Neck1 0 60 27
      Head Neck2 0 80 28 0 82 45
      *Arm Chest 16 15 18 45 3 22; *Crest Body 12 15 -28 24 6 -36; Tail1 Body 0 20 -35 0 15 -49
      """),
    .init(132, 1785, 1.2861, 0.9348, """
      Body - 0 25 0; Chest Body 0 50 0; Head Chest 0 74 5 0 95 8; *Arm Chest 30 70 3 48 74 4
      """),
    .init(140, 3520, 1.4113, 1.4879, """
      Body - 0 50 -5; Chest Body 0 58 10; Head Chest 0 55 20 0 50 45
      *Thigh Body 28 27 -12; *Foot Thigh 24 8 -10 8 6 -10; *FrontHip Chest 28 27 6
      *FrontFoot FrontHip 24 8 8 8 6 9
      """),
    .init(141, 7890, 1.3668, 0.5912, """
      Body - 0 48 -20; Chest Body 0 66 -4; Head Chest 0 80 0 0 78 40
      *Arm Chest 10 70 -2; *Elbow Arm 25 71 0; *Hand Elbow 36 88 0 46 32 2
      *Thigh Body 7 47 -20; *Knee Thigh 18 33 16; *Foot Knee 16 9 -4 19 2 20; Tail1 Body 0 42 -25 0 6 -47
      """),
    .init(143, 645, 1.2766, 0.6924, """
      Body - 0 25 0; Chest Body 0 50 0; Head Chest 0 71 0 0 88 2; *Ear Head 14 92 -4 15 99 -5
      *Arm Chest 24 60 0; *Hand Arm 38 61 0 48 60 0
      *Thigh Body 18 14 0; *Foot Thigh 20 6 -5 21 3 20
      """),
    .init(161, 51140, 0.5897, 0.3973, """
      Body - 0 12 -5; Chest Body 0 30 -27; Head Chest 0 55 -2 0 60 30; *Ear Head 12 76 -8 22 95 0
      *Arm Head 36 57 0 48 58 5; *Foot Chest 10 34 -2 19 28 -6; Tail1 Body 0 10 10 0 12 45
      """),
    .init(162, 1869, 0.8248, 3.8073, """
      Body - 0 45 -8; Chest Body 0 45 15; Head Chest 0 55 35 0 60 45; *Ear Head 32 76 38 47 97 36
      *Thigh Body 24 20 10; *Foot Thigh 24 10 10 24 6 12; *FrontHip Chest 24 30 28
      *FrontFoot FrontHip 24 10 28 24 3 28; Tail1 Body 0 45 -20; Tail2 Tail1 0 44 -34 0 44 -49
      """),
    .init(165, 1386, 1.1548, 1.1504, """
      Body - 0 30 -2; Chest Body 0 45 10; Head Chest 0 60 28 0 60 45; *Ear Head 8 76 36 8 98 32
      *Wing1 Chest 12 65 15; *Wing2 Wing1 26 80 -5 40 78 -25; *Thigh Body 22 17 0
      *Foot Thigh 27 10 1 32 6 2
      """),
    .init(166, 1410, 0.6318, 0.5275, """
      Body - 0 34 5; Chest Body 0 44 6; Head Chest 0 55 8 0 62 35; *Ear1 Head 14 72 37
      *Ear2 Ear1 20 82 40 16 98 10
      *Wing1 Chest 8 49 -2; *Wing2 Wing1 22 48 -15 32 37 -32
      *Arm1 Chest 12 45 8; *Hand1 Arm1 32 45 8 46 45 8; *Arm2 Chest 14 34 8; *Hand2 Arm2 32 33 8 46 31 8
      *Thigh Body 10 22 8; *Knee Thigh 10 15 10; *Foot Knee 10 7 0 10 3 18
      """),
    .init(169, 3482, 1.8799, 0.3653, """
      Body - 0 27 -3; Chest Body 0 36 -1; Head Chest 0 45 9 0 49 28
      *Ear Head 5 52 16 9 70 0; *Wing1 Chest 7 44 -4; *Wing2 Wing1 23 78 -4 45 97 -4
      *Wing3 Body 7 33 -4; *Wing4 Wing3 18 23 -4 28 5 -4
      """),
    .init(170, 6626, 1.6780, 1.2739, """
      Body - 0 30 -12; Chest Body 0 42 -12 0 58 -12; *Thigh Body 9 12 -12; *Foot Thigh 12 6 -11 13 2 -7
      *Ear1 Body 2 35 -45; *Ear2 Ear1 10 90 -30; *Ear3 Ear2 28 92 22; *Ear4 Ear3 37 65 38 40 20 43
      """),
    .init(171, 455, 1.0832, 1.6423, """
      Body - 0 45 2; Chest Body 0 48 15 0 55 35; *Arm Chest 22 36 14 42 33 17; Crest1 Chest 0 80 25
      Crest2 Crest1 0 88 38 0 70 45
      Tail1 Body 0 47 -12; Tail2 Tail1 0 47 -22; Tail3 Tail2 0 47 -30 0 47 -46
      """),
    .init(173, 1306, 1.1112, 1.0319, """
      Body - 0 28 8; Chest Body 0 45 10; Head Chest 0 62 12 0 85 15; *Ear Head 25 68 10 48 70 10
      Crest Head 0 92 20 0 90 38
      *Arm Chest 22 34 36 30 32 46; *Thigh Body 16 12 12; *Foot Thigh 16 5 12 15 1 14
      Tail Body 0 18 -18 0 25 -38
      """),
    .init(175, 1294, 0.9420, 0.8295, """
      Body - 0 28 0; Chest Body 0 45 0; Head Chest 0 62 0 0 85 0; *Arm Chest 40 51 12 48 52 22
      *Thigh Body 17 13 0; *Foot Thigh 18 6 -4 18 3 12
      """),
    .init(176, 1386, 0.5678, 0.6515, """
      Body - 0 25 -3; Chest Body 0 39 5; Neck Chest 0 50 13; Head Neck 0 65 19 0 80 25
      *Wing1 Chest 20 45 -9 42 61 -39; *Thigh Body 14 17 -6; *Knee Thigh 16 11 -3; *Foot Knee 15 6 -5 24 3 13
      *Crest Chest 17 39 16 38 42 37
      """),
    .init(177, 484, 0.7432, 1.2010, """
      Body - 0 30 4; Chest Body 0 45 6 0 62 8; *Wing1 Chest 41 48 12 40 22 0; Crest Chest 0 73 13 0 95 -12
      *Thigh Body 14 14 1; *Foot Thigh 14 7 0 15 2 15; Tail1 Body 0 27 -22 0 20 -45
      """),
    .init(178, 1188, 0.4694, 0.7389, """
      Body - 0 27 5; Chest Body 0 47 5; Head Chest 0 68 5 0 83 12
      *Wing1 Chest 23 55 6 38 17 6; *Crest Head 9 77 -12 9 22 -44
      *Thigh Body 17 17 6; *Knee Thigh 18 10 7; *Foot Knee 18 4 6 19 2 28
      """),
    .init(179, 1336, 0.8879, 1.6277, """
      Body - 0 45 -5; Chest Body 0 48 14; Head Chest 0 54 30 0 52 47; *Ear Head 16 62 33 36 61 33
      *Thigh Body 15 22 -7; *Foot Thigh 15 10 -6 15 2 -5; *FrontHip Chest 15 22 22
      *FrontFoot FrontHip 15 10 22 15 2 23
      Tail1 Body 0 47 -22; Tail2 Tail1 0 55 -33; Tail3 Tail2 0 72 -41 0 90 -43
      """),
    .init(180, 3548, 0.6483, 1.0540, """
      Body - 0 25 22; Chest Body 0 45 25; Head Chest 0 62 32 0 75 42; *Ear Head 22 80 30 41 80 30
      *Arm Chest 28 47 30; *Hand Arm 38 47 34 48 47 37
      *Thigh Body 28 24 24; *Foot Thigh 26 8 23 26 4 33; Tail1 Body 0 20 5; Tail2 Tail1 0 16 -18 0 10 -42
      """),
    .init(185, 2542, 1.1786, 0.2285, """
      Body - 0 25 -5; Chest Body 0 55 -5; Head Chest 0 70 -5 0 82 -5; Crest Head 0 88 -5 0 98 -5
      *Arm Chest 9 58 -5; *Elbow Arm 20 58 -5; *Hand Elbow 30 58 -5 42 58 -5
      *Thigh Body 7 15 -8; *Foot Thigh 8 8 -10 8 2 25
      """),
    .init(186, 3590, 1.1065, 1.0765, """
      Body - 0 32 -25; Chest Body 0 50 -28; Head Chest 0 65 -20 0 75 -10; Jaw Head 0 60 -18 0 54 0
      Crest Head 0 65 0 0 64 48
      *Arm Chest 20 50 -27; *Elbow Arm 31 50 -27; *Hand Elbow 41 50 -27 49 50 -27
      *Thigh Body 22 32 -23; *Knee Thigh 25 18 -24; *Foot Knee 21 6 -33 28 4 -18
      """),
    .init(187, 18790, 1.2285, 0.8741, """
      Body - 0 25 10; Chest Body 0 38 12 0 52 14; *Ear Chest 16 48 22 26 64 24; *Crest1 Chest 1 67 15
      *Crest2 Crest1 24 88 15 48 99 15
      *Arm Chest 17 25 38 19 22 47; *Thigh Body 14 14 0; *Foot Thigh 17 7 -7 17 2 -12; Tail1 Body 0 22 -22
      Tail2 Tail1 0 18 -36 0 27 -46
      """),
    .init(188, 4588, 1.8069, 1.1899, """
      Body - 0 25 5; Chest Body 0 45 6 0 75 6; *Ear Chest 22 75 -5 45 75 -5; Crest Chest 0 85 3 0 96 3
      *Arm Chest 17 30 36 19 22 42; *Thigh Body 12 13 -2; *Foot Thigh 12 6 -3 12 3 6
      Tail Body 0 27 -34 0 20 -46
      """),
    .init(189, 3599, 1.1533, 0.5416, """
      Body - 0 22 6; Chest Body 0 38 8 0 50 8; *Arm Chest 20 30 6 40 30 6; Crest Chest 0 54 7 0 85 7
      *Thigh Body 7 10 6; *Foot Thigh 7 5 6 7 2 18; Tail Body 0 12 -24 0 10 -46
      """),
    .init(190, 4558, 0.8354, 1.4068, """
      Body - 0 25 32; Chest Body 0 37 33; Head Chest 0 48 34 0 75 36; *Ear Head 28 68 38 44 80 38
      *Arm Chest 10 42 33; *Elbow Arm 22 42 33; *Hand Elbow 33 43 33 43 44 33
      *Thigh Body 8 18 33; *Knee Thigh 8 11 33; *Foot Knee 8 5 33 8 1 44
      Tail1 Body 0 22 24; Tail2 Tail1 0 22 2; Tail3 Tail2 0 22 -20 0 22 -46
      """),
    .init(191, 912, 0.9604, 0.5159, """
      Body - 0 18 0; Chest Body 0 38 0; Head Chest 0 58 0 0 74 0; Crest Head 0 78 0 0 92 0
      *Ear Crest 3 93 0 40 93 0
      """),
    .init(192, 1552, 1.1147, 0.5223, """
      Body - 0 20 -22; Chest Body 0 38 -22; Neck Chest 0 50 -24; Head Neck 0 70 -5 0 70 40
      *Arm Chest 9 38 -23 45 38 -22
      *Thigh Body 5 11 -23; *Foot Thigh 6 5 -20 15 2 20
      """),
    .init(194, 958, 1.3233, 0.9789, """
      Body - 0 20 10; Chest Body 0 34 10; Head Chest 0 42 12 0 70 12; *Ear Head 28 70 10 48 70 10
      *Thigh Body 9 12 11; *Foot Thigh 10 5 12 10 2 18; Tail1 Body 0 12 -5; Tail2 Tail1 0 18 -22 0 32 -44
      """),
    .init(195, 4632, 0.6069, 1.3210, """
      Body - 0 20 12; Chest Body 0 45 13; Head Chest 0 65 14 0 88 17; *Arm Chest 32 57 20
      *Hand Arm 32 57 34 32 57 48
      *Thigh Body 19 13 12; *Foot Thigh 19 5 12 20 2 25; Tail1 Body 0 18 -10; Tail2 Tail1 0 19 -26 0 20 -46
      """),
    .init(198, 2406, 0.6682, 1.1820, """
      Body - 0 24 9; Chest Body 0 34 14; Neck Chest 0 44 18; Head Neck 0 53 21 0 73 22
      *Wing1 Chest 15 36 7 29 40 -17
      Tail1 Body 0 31 -4; Tail2 Tail1 0 34 -19 0 38 -41
      *Thigh Body 10 16 10; *Knee Thigh 11 11 13; *Foot Knee 11 5 11 14 3 22
      """),
    .init(199, 1652, 0.6846, 0.7732, """
      Body - 0 20 18; Chest Body 0 38 18; Head Chest 0 52 18 0 78 20; Jaw Head 0 56 25 0 55 45
      *Ear Head 28 74 22 40 88 24
      *Arm Chest 24 43 18; *Hand Arm 36 44 30 48 46 44; *Thigh Body 30 18 14; *Foot Thigh 30 7 15 29 2 25
      Tail1 Body 0 22 -8; Tail2 Tail1 0 15 -26 0 18 -48
      """),
    .init(202, 1186, 1.1253, 1.0346, """
      Body - 0 25 5; Chest Body 0 45 5; Head Chest 0 65 3 0 88 0; *Arm Chest 20 59 16 47 66 48
      *Thigh Body 12 15 10; *Foot Thigh 15 7 12 15 3 20; Tail1 Body 0 9 -15; Tail2 Tail1 0 5 -30 0 4 -48
      """),
    .init(207, 1504, 1.0061, 0.3102, """
      Body - 0 47 -12; Chest Body 0 57 -12; Head Chest 0 68 -10 0 82 -5; *Ear Head 10 84 -2 14 98 -10
      *Arm Chest 16 64 -10; *Hand Arm 26 71 -10 38 82 0; *Wing Chest 14 56 -15 36 56 -12
      *Thigh Body 10 50 -18; *Foot Thigh 14 44 -18 17 40 10; Tail1 Body 0 44 -18; Tail2 Tail1 0 36 -17
      Tail3 Tail2 0 28 -17 0 5 -17
      """),
    .init(208, 2894, 2.3518, 5.5311, """
      Body - 0 40 -12; Chest Body 0 42 5; Neck1 Chest 0 42 16; Head Neck1 0 46 27 0 58 45
      Jaw Head 0 35 30 0 25 45
      Tail1 Body 0 38 -20; Tail2 Tail1 0 38 -27; Tail3 Tail2 0 38 -35; Tail4 Tail3 0 36 -41 0 36 -49
      """),
    .init(209, 2308, 1.2119, 0.8096, """
      Body - 0 22 2; Chest Body 0 36 2; Head Chest 0 50 5 0 80 10; *Ear Head 22 90 -20 28 98 -45
      *Crest Head 30 84 5 48 82 -12
      *Arm Chest 16 41 2 31 41 2; *Thigh Body 10 14 3; *Foot Thigh 10 6 3 11 3 20
      """),
  ]

  // 211 to 285
  static let third: [PersonalSkeleton] = [
    .init(211, 920, 1.3708, 1.9995, """
      Body - 0 48 15; Chest Body 0 50 26 0 48 46; Tail1 Body 0 48 0; Tail2 Tail1 0 48 -14 0 48 -40
      """),
    .init(216, 1088, 0.8337, 0.6572, """
      Body - 0 20 5; Chest Body 0 34 5; Head Chest 0 48 0 0 65 10; *Ear Head 26 80 -5 40 90 -5
      *Arm Chest 17 38 8; *Hand Arm 26 40 26 34 43 44; *Thigh Body 12 12 5; *Foot Thigh 12 5 4 12 2 18
      Tail Body 0 14 -18 0 13 -40
      """),
    .init(217, 4372, 1.3007, 0.6374, """
      Body - 0 28 15; Chest Body 0 55 18; Head Chest 0 80 18 0 88 42; Jaw Head 0 80 28 0 79 45
      *Arm Chest 14 70 14; *Elbow Arm 28 65 14; *Hand Elbow 40 58 16 48 52 17
      *Thigh Body 12 22 18; *Knee Thigh 14 13 18; *Foot Knee 14 5 18 15 2 35; Tail Body 0 25 -12 0 24 -45
      """),
    .init(218, 1294, 0.8377, 1.1648, """
      Body - 0 10 8; Chest Body 0 28 14; Head Chest 0 46 18 0 55 42; Tail1 Body 0 8 -8; Tail2 Tail1 0 5 -24
      Tail3 Tail2 0 3 -38 0 2 -49
      """),
    .init(219, 4672, 0.9169, 1.4525, """
      Body - 0 12 0; Chest Body 0 25 12; Neck Chest 0 42 14; Head Neck 0 58 18 0 68 40
      Crest Body 0 30 -22 0 85 -22
      """),
    .init(220, 908, 1.4526, 1.6592, """
      Body - 0 35 -12; Chest Body 0 40 8; Head Chest 0 42 25 0 35 45
      *Thigh Body 14 12 -16; *Foot Thigh 15 5 -15 15 1 -13; *FrontHip Chest 15 12 18
      *FrontFoot FrontHip 16 5 20 16 1 22
      """),
    .init(221, 2076, 1.0635, 1.3637, """
      Body - 0 40 -15; Chest Body 0 45 8; Head Chest 0 38 18 0 25 38
      *Thigh Body 15 12 -18; *Foot Thigh 15 5 -18 15 1 -12; *FrontHip Chest 16 12 18
      *FrontFoot FrontHip 16 5 18 16 1 25
      """),
    .init(223, 1104, 0.6315, 1.2625, """
      Body - 0 58 5; Chest Body 0 60 18 0 60 45; *Arm Chest 18 57 22 48 54 23; Crest Body 0 70 -15 0 96 -42
      Tail1 Body 0 55 -12; Tail2 Tail1 0 52 -20; Tail3 Tail2 0 50 -32 0 20 -46
      """),
    .init(224, 4629, 1.5464, 1.1959, """
      Body - 0 13 10; Chest Body 0 35 8; Head Chest 0 50 5 0 78 5; *Arm1 Body 14 14 20 46 14 32
      *Arm2 Body 12 12 -5 30 8 -40
      """),
    .init(226, 338, 3.6015, 4.0569, """
      Body - 0 62 8; Chest Body 0 68 18 0 68 30; *Ear Chest 8 78 30 11 98 45; *Wing1 Chest 16 63 15
      *Wing2 Wing1 37 42 13 49 5 12
      Tail1 Body 0 66 -10; Tail2 Tail1 0 66 -18 0 66 -45
      """),
    .init(227, 4006, 1.2033, 1.0119, """
      Body - 0 33 0; Chest Body 0 45 10; Neck Chest 0 54 18; Head Neck 0 70 24 0 78 30
      Jaw Head 0 73 23 0 62 36; *Wing1 Chest 6 51 12; *Wing2 Wing1 23 62 -2 44 70 -18
      *Thigh Body 6 30 -2; *Knee Thigh 6 15 -7; *Foot Knee 6 5 -2 6 3 9
      Tail1 Body 0 37 -18; Tail2 Tail1 0 47 -30 0 53 -46
      """),
    .init(228, 1656, 0.4464, 1.1000, """
      Body - 0 52 -18; Chest Body 0 53 8; Neck Chest 0 68 18; Head Neck 0 78 28 0 76 45
      Jaw Head 0 68 30 0 63 45; *Ear Head 22 88 28 46 98 30
      *Thigh Body 28 48 -26; *Knee Thigh 30 25 -34; *Foot Knee 30 7 -34 30 3 -25; *FrontHip Chest 28 45 12
      *FrontKnee FrontHip 30 24 12; *FrontFoot FrontKnee 30 7 12 30 3 19
      Tail1 Body 0 58 -34; Tail2 Tail1 0 62 -41 0 68 -49
      """),
    .init(230, 1464, 0.3500, 0.7895, """
      Body - 0 40 0; Chest Body 0 52 3; Neck Chest 0 62 4; Head Neck 0 70 6 0 66 45
      *Crest Head 14 85 8 28 98 8; Crest3 Chest 0 50 -12 0 58 -35
      Tail1 Body 0 28 -12; Tail2 Tail1 0 16 -22; Tail3 Tail2 0 5 -18; Tail4 Tail3 0 4 -6 0 12 -5
      """),
    .init(234, 1432, 0.5846, 0.8191, """
      Body - 0 42 -25; Chest Body 0 44 12; Neck Chest 0 55 20; Head Neck 0 68 30 0 64 46
      *Ear Head 12 75 30 28 70 28; *Crest Head 12 80 32 35 92 33
      *Thigh Body 14 40 -30; *Knee Thigh 14 20 -36; *Foot Knee 14 5 -36 14 1 -28; *FrontHip Chest 13 36 16
      *FrontKnee FrontHip 14 20 12; *FrontFoot FrontKnee 14 5 12 14 1 18; Tail Body 0 50 -35 0 42 -47
      """),
    .init(237, 4442, 0.9572, 0.7453, """
      Body - 0 32 14; Chest Body 0 42 14; Head Chest 0 53 14 0 78 14
      *Arm Chest 12 46 14; *Elbow Arm 24 46 14; *Hand Elbow 36 46 14 48 46 14
      *Thigh Body 9 27 14; *Knee Thigh 13 18 15; *Foot Knee 17 8 12 20 3 35; Tail1 Body 0 29 -4
      Tail2 Tail1 0 29 -22 0 29 -48
      """),
    .init(238, 4626, 0.7839, 0.6844, """
      Body - 0 17 6; Chest Body 0 28 6; Head Chest 0 36 6 0 65 8; *Arm Chest 16 30 6 37 29 6
      *Thigh Body 12 11 5; *Foot Thigh 13 5 3 13 2 14
      """),
    .init(239, 4387, 1.4746, 0.5142, """
      Body - 0 35 0; Chest Body 0 46 0 0 65 0; *Ear Chest 7 70 0 7 98 0; *Arm Chest 17 44 0
      *Hand Arm 32 44 0 47 44 0; *Thigh Body 6 18 0; *Foot Thigh 6 7 -4 6 2 20
      """),
    .init(240, 4522, 0.7184, 0.6854, """
      Body - 0 25 5; Chest Body 0 42 5; Head Chest 0 52 5 0 75 12
      *Arm Chest 12 44 5; *Elbow Arm 25 44 5; *Hand Elbow 38 44 5 48 44 5
      *Thigh Body 13 17 3; *Foot Thigh 14 7 2 15 2 22; Tail1 Body 0 22 -16; Tail2 Tail1 0 24 -28 0 25 -47
      """),
    .init(242, 1414, 1.1953, 1.0014, """
      Body - 0 25 -5; Chest Body 0 50 -5; Head Chest 0 70 0 0 88 0; *Ear Head 20 82 -10 26 96 -10
      *Arm Chest 24 66 10 33 55 32; *Thigh Body 16 11 -5; *Foot Thigh 16 5 -10 16 3 8
      """),
    .init(244, 4316, 0.9412, 0.8484, """
      Body - 0 40 -5; Chest Body 0 45 18; Head Chest -3 60 30 -5 55 47; Crest1 Chest 5 68 15
      Crest2 Crest1 0 95 -15 -12 70 -47
      LFrontHip Chest 18 40 22; LFrontKnee LFrontHip 24 20 24; LFrontFoot LFrontKnee 28 8 26 30 3 36
      RFrontHip Chest -18 40 24; RFrontKnee RFrontHip -20 20 26; RFrontFoot RFrontKnee -26 8 28 -30 3 37
      LThigh Body 12 38 -3; LKnee LThigh 13 22 -10; LFoot LKnee 13 8 -14 14 3 -4
      RThigh Body -18 38 -3; RKnee RThigh -24 22 -10; RFoot RKnee -28 8 -14 -32 3 -5
      """, turn: -42),
    .init(245, 7808, 1.5462, 2.9728, """
      Body - 0 52 26; Chest Body 0 52 36; Neck Chest 0 60 41; Head Neck 0 66 45 0 57 49; Crest1 Head 0 75 38
      Crest2 Crest1 0 83 27 0 88 12
      *Thigh Body 5 48 25; *Knee Thigh 6 25 22; *Foot Knee 6 5 20.5 6 1 22; *FrontHip Chest 5 42 37
      *FrontKnee FrontHip 6 22 37; *FrontFoot FrontKnee 6 5 38 6 1 40
      *Tail1 Body 5 51 21; *Tail2 Tail1 18 51 0; *Tail3 Tail2 33 51 -24 48 51 -47
      """),
    .init(265, 3127, 0.4477, 1.2867, """
      Body - 0 18 -10; Chest Body 0 25 12; Neck1 Chest 0 38 18; Head Neck1 0 52 26 0 55 40
      Crest Head 0 74 32 0 97 36
      Tail1 Body 0 18 -20; Tail2 Tail1 0 18 -30; Tail3 Tail2 0 22 -39 0 48 -48
      """),
    .init(269, 1316, 1.1867, 0.6888, """
      Body - 0 45 22; Chest Body 0 58 25; Head Chest 0 72 28 0 82 32; *Ear Head 8 82 36 14 97 37
      *Wing1 Chest 5 55 2; *Wing2 Wing1 25 55 -25 46 65 -46
      """),
    .init(270, 3996, 1.9599, 1.9325, """
      Body - 0 30 -5; Chest Body 0 38 10; Head Chest 0 50 8 0 65 12; Crest Head 0 74 0 0 95 0
      *Thigh Body 24 22 -20; *Foot Thigh 25 10 -23 26 3 -25; *FrontHip Chest 24 22 13
      *FrontFoot FrontHip 26 10 14 27 3 17
      """),
    .init(272, 2729, 1.4424, 0.7237, """
      Body - 0 28 2; Chest Body 0 45 4; Head Chest 0 60 2 0 80 0; Crest Head 0 86 0 0 98 0
      *Arm Chest 17 43 5; *Elbow Arm 28 43 5; *Hand Elbow 37 43 5 49 43 6
      *Thigh Body 12 20 0; *Foot Thigh 13 8 0 13 2 3; Tail Body 0 20 -30 0 8 -46
      """),
    .init(276, 4572, 3.8082, 1.9370, """
      Body - 0 38 12; Chest Body 0 58 24; Head Chest 0 76 30 0 90 34
      *Wing1 Chest 6 66 22; *Wing2 Wing1 20 90 26 44 66 18
      *Thigh Body 3 18 18; *Foot Thigh 3 8 19 3 2 25; Tail1 Body 0 25 0 0 23 -45
      """),
    .init(277, 3532, 2.4707, 1.0097, """
      Body - 0 50 10; Chest Body 0 68 22; Head Chest 0 86 30 0 92 45; Crest Head 0 92 20 0 90 2
      *Wing1 Chest 6 76 28; *Wing2 Wing1 24 92 30 46 72 25; *Thigh Body 3 42 10; *Foot Thigh 3 33 12 4 28 22
      Tail1 Body 0 40 -8; Tail2 Tail1 0 25 -24 0 2 -48
      """),
    .init(278, 4654, 7.6023, 3.0770, """
      Body - 0 40 -1; Chest Body 0 48 7 0 53 35
      *Wing1 Chest 5 46 0; *Wing2 Wing1 27 46 0 47 46 0
      Tail1 Body 0 39 -17 0 37 -44
      """),
    .init(279, 4544, 2.2821, 1.2577, """
      Body - 0 23 -14; Chest Body 0 45 -15; Neck Chest 0 66 -10; Head Neck 0 82 -8 0 91 -4
      Jaw Head 0 74 -2 0 43 28; *Wing1 Chest 15 56 -11; *Wing2 Wing1 28 56 -11 46 56 -12
      Tail1 Body 0 27 -29 0 46 -46; *Thigh Body 5 11 -11; *Foot Thigh 5 5 -13 5 2 -3
      """),
    .init(283, 2676, 1.1184, 0.8730, """
      Body - 0 50 0; Chest Body 0 58 0; Crest Chest 0 74 0 0 98 0
      *Thigh Body 13 50 -13; *Knee Thigh 33 37 -33; *Foot Knee 44 18 -44 49 2 -49; *FrontHip Chest 13 50 13
      *FrontKnee FrontHip 33 37 33; *FrontFoot FrontKnee 44 18 44 49 2 49
      """),
    .init(284, 1102, 1.5118, 0.5102, """
      Body - 0 25 12; Chest Body 0 35 20; Crest Chest 0 55 18 0 87 18; *Wing1 Chest 8 33 31
      *Wing2 Wing1 30 50 32 48 90 32; Tail1 Body 0 15 -8 0 10 -40
      """),
    .init(285, 4470, 1.3092, 1.3092, """
      Body - 0 26 0; Chest Body 0 42 0 0 80 0; Crest Chest 0 86 0 0 99 0
      *Thigh Body 12 14 0; *Foot Thigh 12 7 0 14 3 8
      """),
  ]

  // 286 to 330
  static let fourth: [PersonalSkeleton] = [
    .init(286, 5999, 1.2182, 1.2439, """
      Body - 4 40 15; Chest Body 4 50 18; Head Chest 5 68 27 6 95 33
      LArm Chest 16 47 25 32 33 32; RArm Chest -10 47 25 -27 36 32
      LThigh Body 22 38 14; LKnee LThigh 37 25 17; LFoot LKnee 37 10 9 43 3 16
      RThigh Body -14 38 14; RKnee RThigh -30 25 17; RFoot RKnee -32 11 9 -42 6 16
      Tail1 Body 4 42 5; Tail2 Tail1 4 45 -20 4 60 -45
      """, turn: 45),
    .init(288, 1502, 1.6381, 0.7551, """
      Body - 0 38 0; Chest Body 0 62 8; Head Chest 0 76 25 0 80 42
      *Arm Chest 11 67 8; *Elbow Arm 26 65 8; *Hand Elbow 38 63 10 49 61 15
      *Thigh Body 7 30 5; *Knee Thigh 12 18 12; *Foot Knee 16 8 12 20 10 25; Tail1 Body 0 32 -15
      Tail2 Tail1 0 36 -26 0 47 -46
      """),
    .init(290, 2052, 1.8885, 2.0691, """
      Body - 0 60 -20; Chest Body 0 62 8; Head Chest 0 65 15 0 65 28; *Ear Head 7 55 30 7 25 48
      *Crest Chest 18 62 -2 37 85 -5
      *Thigh Body 18 50 -5; *Knee Thigh 38 70 -15; *Foot Knee 42 25 -32 46 2 -28; *FrontHip Chest 14 50 12
      *FrontKnee FrontHip 30 62 12; *FrontFoot FrontKnee 32 32 23 30 11 30
      """),
    .init(293, 1262, 0.9970, 0.7986, """
      Body - 0 25 -5; Chest Body 0 42 -5 0 62 -2; *Ear Chest 18 68 0 34 84 10; *Arm Chest 22 33 24 25 30 40
      *Thigh Body 13 13 -5; *Foot Thigh 14 6 -12 14 3 12
      """),
    .init(294, 1716, 1.5317, 0.5687, """
      Body - 0 30 -8; Chest Body 0 45 -8; Head Chest 0 55 5 0 68 35; Jaw Head 0 42 10 0 35 42
      *Ear Head 13 72 -2 20 90 -2
      *Arm Chest 17 46 3; *Elbow Arm 30 46 3; *Hand Elbow 39 46 3 49 46 3
      *Thigh Body 13 22 2; *Foot Thigh 15 7 -2 18 2 25; Tail Body 0 24 -38 0 22 -48
      """),
    .init(295, 4465, 1.1481, 1.2443, """
      Body - 0 25 5; Chest Body 0 48 10; Head Chest 0 62 22 0 72 40; Jaw Head 0 50 26 0 43 42
      Crest Head 0 78 30 0 97 25
      *Arm Chest 18 61 18; *Elbow Arm 28 61 26; *Hand Elbow 38 61 36 48 61 45
      *Thigh Body 24 25 10; *Foot Thigh 27 8 6 28 3 20; Tail1 Body 0 20 -5; Tail2 Tail1 0 35 -18
      Tail3 Tail2 0 50 -30 0 58 -46
      """),
    .init(297, 694, 1.6354, 1.0387, """
      Body - 0 28 8; Chest Body 0 58 8; Head Chest 0 76 12 0 90 14
      *Arm Chest 16 68 10; *Elbow Arm 30 65 12; *Hand Elbow 38 62 14 48 61 18; *Thigh Body 14 24 10
      *Foot Thigh 13 6 8 13 2 15
      """),
    .init(298, 4968, 0.9223, 3.3013, """
      Body - 0 40 38; Chest Body 0 50 38 0 65 38; *Ear Chest 22 72 39 30 88 39; *Thigh Body 12 14 40
      *Foot Thigh 13 8 40 14 5 42
      Tail1 Body 0 40 24; Tail2 Tail1 0 40 5; Tail3 Tail2 0 42 -20; Tail4 Tail3 0 40 -27 0 40 -45
      """),
    .init(299, 1372, 1.4270, 1.0226, """
      Body - 0 30 -10; Chest Body 0 50 -10; Head Chest 0 65 -5 0 65 35; *Arm Chest 24 36 -5 38 35 20
      *Thigh Body 13 18 -12; *Foot Thigh 13 8 -12 13 2 -10
      """),
    .init(300, 1212, 0.8561, 1.3029, """
      Body - 0 18 15; Chest Body 0 22 27; Head Chest 0 32 30 0 52 40; *Ear Head 22 68 30 42 88 30
      *Thigh Body 10 11 13; *Foot Thigh 11 5 11 11 2 12; *FrontHip Chest 10 11 29
      *FrontFoot FrontHip 11 5 30 11 2 31
      Tail1 Body 0 14 6; Tail2 Tail1 0 20 -10; Tail3 Tail2 0 40 -20; Tail4 Tail3 0 65 -32 0 90 -42
      """),
    .init(301, 1344, 0.7663, 1.0583, """
      Body - 0 42 -5; Chest Body 0 43 18; Neck Chest 0 52 26; Head Neck 0 62 32 0 65 45
      *Ear Head 22 80 28 44 90 28
      *Thigh Body 10 36 -8; *Knee Thigh 10 20 -11; *Foot Knee 10 6 -10 10 1 -9; *FrontHip Chest 10 32 25
      *FrontKnee FrontHip 10 18 27; *FrontFoot FrontKnee 10 6 27 10 1 28
      Tail1 Body 0 44 -14; Tail2 Tail1 0 47 -28; Tail3 Tail2 0 60 -38 0 82 -43
      """),
    .init(302, 1694, 0.6244, 0.5020, """
      Body - 0 32 -20; Chest Body 0 42 -15; Head Chest 0 52 -5 0 65 20; *Ear Head 38 65 -15 48 92 -40
      *Arm Chest 12 43 -15; *Elbow Arm 32 33 -25; *Hand Elbow 42 18 -12 42 5 -2; *Thigh Body 12 24 -18
      *Knee Thigh 21 14 -18; *Foot Knee 21 5 -25 22 1 -8
      """),
    .init(304, 4142, 0.7344, 1.1990, """
      Body - 0 42 -20; Chest Body 0 45 0; Head Chest 0 52 12 0 60 42
      *Thigh Body 24 24 -34; *Foot Thigh 30 10 -38 32 3 -42; *FrontHip Chest 24 24 0
      *FrontFoot FrontHip 30 10 4 32 3 8
      """),
    .init(305, 1976, 1.1664, 1.7889, """
      Body - 0 45 -15; Chest Body 0 50 10; Head Chest 0 50 22 0 45 42; *Thigh Body 25 28 -24
      *Foot Thigh 30 12 -24 30 3 -18; *FrontHip Chest 25 28 5; *FrontFoot FrontHip 30 12 5 30 3 10
      Tail Body 0 35 -36 0 27 -48
      """),
    .init(307, 4296, 0.8118, 0.4463, """
      Body - 0 36 -8; Chest Body 0 46 -5; Head Chest 0 56 -8 0 75 0; Crest Head 0 88 -15 0 99 -17
      *Ear Head 24 65 -5 42 64 -5
      *Arm Chest 8 52 -5; *Elbow Arm 22 52 -4; *Hand Elbow 36 52 -4 48 52 -3
      *Thigh Body 8 30 -8; *Knee Thigh 8 17 -7; *Foot Knee 8 5 -8 8 2 10
      """),
    .init(308, 2767, 0.9489, 0.2972, """
      Body - 0 42 -2; Chest Body 0 52 0; Head Chest 0 62 0 0 76 5; *Ear Head 11 76 10 21 75 10
      Crest Head 0 86 -8 0 97 -25
      *Arm Chest 3 55 0; *Elbow Arm 20 55 0; *Hand Elbow 37 55 0 49 55 2
      *Thigh Body 6 36 -1; *Knee Thigh 18 18 3; *Foot Knee 27 5 -2 28 2 25
      """),
    .init(313, 1356, 0.9287, 0.5113, """
      Body - 0 22 8; Chest Body 0 38 8; Head Chest 0 50 8 0 65 15; *Ear Head 16 72 25 23 95 38
      *Arm Chest 22 42 8 25 40 35; *Wing Chest 14 42 -20 45 42 -36
      *Thigh Body 20 14 12; *Foot Thigh 21 6 14 22 2 18; Tail Body 0 16 -18 0 14 -34
      """),
    .init(314, 1448, 0.8329, 0.5195, """
      Body - 0 28 0; Chest Body 0 45 0; Head Chest 0 57 5 0 75 12; *Ear Head 13 80 36 24 97 28
      *Arm Chest 24 49 5 32 48 32; *Wing Chest 16 50 -24 45 50 -40; *Thigh Body 20 16 4
      *Foot Thigh 21 7 3 22 2 4
      """),
    .init(316, 874, 1.0330, 1.2861, """
      Body - 0 18 0; Chest Body 0 35 0 0 55 0; Crest1 Chest 0 64 3; Crest2 Crest1 14 80 -12 33 98 -35
      *Arm Chest 36 22 25 46 21 36; Tail Body 0 4 -25 0 2 -46
      """),
    .init(317, 1248, 1.1413, 1.1128, """
      Body - 0 18 5; Chest Body 0 45 5; Head Chest 0 68 10 0 90 12; *Arm Chest 28 47 15 40 45 24
      *Crest Head 12 80 33 28 63 34
      """),
    .init(318, 3639, 1.1210, 0.8692, """
      Body - 0 46 28; Chest Body 0 47 34 0 50 45; Jaw Chest 0 40 20 0 33 46; *Arm Body 18 43 12 48 43 10
      Tail1 Body 0 47 14; Tail2 Tail1 0 47 -4; Tail3 Tail2 0 46 -24 0 46 -46
      """),
    .init(319, 6853, 0.9672, 0.6581, """
      Body - 0 42 34; Chest Body 0 42 40 0 41 48; Jaw Body 0 30 0 0 27 28; Tail1 Body 0 42 15
      Tail2 Tail1 0 42 -10; Tail3 Tail2 0 41 -35 0 41 -49; Crest Tail1 0 60 0 0 95 -17
      *Arm Tail2 20 41 -15 48 41 -28
      """),
    .init(322, 1042, 0.6688, 1.2287, """
      Body - 0 42 -28; Chest Body 0 42 -5; Neck Chest 0 38 6; Head Neck 0 52 22 0 62 42
      *Ear Head 12 80 22 28 93 23; *Thigh Body 28 28 -34; *Foot Thigh 36 12 -36 36 3 -34
      *FrontHip Chest 28 26 -6; *FrontFoot FrontHip 36 12 -3 36 3 -2
      """),
    .init(324, 4494, 1.3498, 2.4192, """
      Body - 0 45 -12; Chest Body 0 45 5; Neck Chest 0 42 14; Head Neck 0 48 35 0 48 48
      *Thigh Body 28 35 -25; *Foot Thigh 30 14 -26 30 3 -26; *FrontHip Chest 28 35 8
      *FrontFoot FrontHip 30 14 12 30 3 13; Tail Body 0 44 -35 0 42 -48
      """),
    .init(325, 1126, 0.6365, 0.4808, """
      Body - 0 4 -5; Chest Body 0 32 -5; Head Chest 0 45 -3 0 65 5; Crest Head 0 80 -5 0 98 -5
      *Arm Head 34 52 -5 48 52 -5
      """),
    .init(326, 1510, 0.9416, 0.9690, """
      Body - 0 28 10; Chest Body 0 50 14; Head Chest 0 66 16 0 78 24; *Ear Head 18 80 10 28 97 3
      *Arm Chest 18 58 10; *Hand Arm 32 58 24 46 62 42
      *Thigh Body 24 25 14; *Foot Thigh 22 8 8 22 3 18; Tail1 Body 0 30 -14; Tail2 Tail1 0 18 -25
      Tail3 Tail2 0 42 -38 0 15 -46
      """),
    .init(327, 1944, 0.7829, 0.4804, """
      Body - 0 16 0; Chest Body 0 27 0; Head Chest 0 37 0 0 58 0; *Ear Head 22 75 0 42 92 0
      *Arm Chest 18 31 0 40 34 0; *Thigh Body 14 11 0; *Foot Thigh 14 4 0 14 1 8
      Tail Body 0 12 -22 0 14 -42
      """),
    .init(328, 36402, 0.7793, 1.1123, """
      Body - 0 38 -25; Chest Body 0 42 -10; Head Chest 0 55 5 0 82 18; Jaw Head 0 65 10 0 55 42
      LThigh Body 30 28 -25; LFoot LThigh 42 10 -29 45 3 -30; RThigh Body -20 30 -35
      RFoot RThigh -26 14 -43 -28 9 -45; LFrontHip Chest 24 36 -3; LFrontFoot LFrontHip 33 16 3 35 9 5
      RFrontHip Chest -25 40 -15; RFrontFoot RFrontHip -39 22 -10 -43 16 -8
      """),
    .init(329, 21071, 2.4095, 1.9473, """
      Body - -5 40 -5; Chest Body 0 47 12; Head Chest 4 57 22 6 62 32
      LEar Head 8 73 34 12 98 38; REar Head 3 73 34 3 98 40
      LWing1 Chest 8 60 12 42 82 12; LWing3 Chest 8 60 6 30 85 -22; RWing1 Chest -6 60 12 -46 82 4
      RWing3 Chest -6 60 18 -36 82 42
      Tail1 Body -8 38 -15; Tail2 Tail1 -11 42 -28; Tail3 Tail2 -13 44 -38 -12 58 -45
      """),
  ]

  // 331 to 386
  static let fifth: [PersonalSkeleton] = [
    .init(331, 1314, 1.6731, 0.8566, """
      Body - 0 35 0; Chest Body 0 52 0 0 68 5; Crest Chest 0 86 -5 0 98 -5; *Arm Chest 22 47 -3
      *Hand Arm 32 48 18 42 55 40; *Thigh Body 13 19 -5; *Foot Thigh 16 8 -5 18 2 -5
      """),
    .init(333, 23750, 1.7086, 1.2050, """
      Body - 10 28 18; Chest Body 10 38 20; Head Chest 10 48 22 14 45 40; Crest1 Head 11 62 25 20 92 30
      LWing1 Chest 20 40 14; LWing2 LWing1 32 45 -8 36 66 -38; RWing1 Chest -2 33 22
      RWing2 RWing1 -22 30 25 -42 38 22; Tail Body 8 32 2 5 10 -30
      """),
    .init(339, 934, 0.6722, 2.2669, """
      Body - 0 42 20; Chest Body 0 42 35 0 40 47; Tail1 Body 0 42 5; Tail2 Tail1 0 42 -12
      Tail3 Tail2 0 42 -28 0 42 -46; *Ear Chest 15 45 46 48 98 38; *Arm Chest 16 28 42 34 18 44
      Crest Body 0 62 7 0 96 8
      """),
    .init(340, 1438, 1.7587, 1.9023, """
      Body - 0 35 15; Chest Body 0 38 28 0 38 45; *Arm1 Body 28 20 20 47 18 21; *Ear1 Chest 24 34 38
      *Ear2 Ear1 45 48 0; *Ear3 Ear2 25 72 -15 22 60 -18; Crest Body 0 70 0 0 97 -2; Tail1 Body 0 30 -12
      Tail2 Tail1 0 26 -30 0 23 -48
      """),
    .init(342, 3504, 1.6173, 1.1254, """
      Body - 0 32 -8; Chest Body 0 52 8; Head Chest 0 68 20 0 80 34; Crest Head 0 85 34 0 97 30
      *Arm Chest 15 58 12; *Elbow Arm 24 48 22; *Hand Elbow 30 45 28 44 22 42
      *Thigh Body 12 24 2; *Foot Thigh 17 16 2 18 8 4; Tail1 Body 0 22 -22; Tail2 Tail1 0 18 -34 0 13 -47
      """),
    .init(343, 40210, 1.1570, 0.5422, """
      Body - 0 10 0; Chest Body 0 30 0; Head Chest 0 45 0 0 70 0; Crest Head 0 85 0 0 98 0
      *Arm Chest 12 37 0; *Hand Arm 32 34 0 46 18 0
      """),
    .init(344, 4560, 0.9486, 0.7451, """
      Body - 0 15 0; Chest Body 0 28 0; Head Chest 0 40 0 0 70 0; *Arm Chest 24 29 0 45 29 0
      """),
    .init(345, 1494, 0.8736, 0.8736, """
      Body - 0 6 0; Chest Body 0 25 0; Neck Chest 0 42 0; Head Neck 0 58 0 0 80 0
      *Crest1 Head 20 92 0 48 90 0; Crest3 Head 0 92 20 0 90 48; Crest5 Head 0 92 -20 0 90 -48
      """),
    .init(346, 1548, 0.6462, 0.7687, """
      Body - 0 8 -18; Chest Body 0 25 -16; Neck1 Chest 0 45 -18; Neck2 Neck1 0 65 -12
      Head Neck2 0 68 12 0 68 45; *Ear1 Head 18 75 12 45 80 15; *Ear2 Head 18 62 12 45 56 12
      *Crest1 Head 6 80 12 20 96 18; *Crest2 Head 6 55 10 20 40 10
      """),
    .init(347, 1559, 1.8657, 1.5352, """
      Body - 0 68 -12; Chest Body 0 68 15; Head Chest 0 68 22 0 68 45; *Arm Chest 11 55 28
      *Hand Arm 11 32 40 11 3 47; *Crest Body 18 68 -10 45 68 -10; *Tail Body 4 70 -38 10 98 -49
      """),
    .init(349, 976, 0.6101, 1.0645, """
      Body - 0 38 -5; Chest Body 0 38 10; Head Chest 0 35 22 0 25 45; *Arm Chest 20 15 5 46 8 0
      Crest Chest 0 70 10 0 98 10
      Tail1 Body 0 36 -18; Tail2 Tail1 0 36 -30 0 36 -48
      """, turn: 180),
    .init(350, 1474, 0.2091, 0.3047, """
      Body - 0 14 24; Back1 Body 0 28 25; Back2 Back1 0 42 26; Back3 Back2 0 56 27; Neck Back3 0 74 27
      Head Neck 0 90 26 0 97 40; *Crest Head 12 96 10 40 92 -35; Tail1 Body 0 11 25 0 5 30
      """),
    .init(352, 4806, 0.9798, 0.9169, """
      Body - 0 25 0; Chest Body 0 43 0; Head Chest 0 56 0 0 72 10; Jaw Head 0 58 8 0 54 26
      *Ear Head 9 82 0 17 97 0
      *Arm Chest 9 48 4; *Elbow Arm 23 49 4; *Hand Elbow 36 49 4 48 50 4
      *Thigh Body 10 22 1; *Knee Thigh 11 13 2; *Foot Knee 11 5 2 11 1 8; Tail1 Body 0 14 -8
      Tail2 Tail1 0 12 -28; Tail3 Tail2 0 25 -46 0 40 -30
      """),
    .init(354, 6981, 1.1684, 1.1369, """
      Body - 0 20 28; Chest Body 0 33 30; Head Chest 0 43 31 0 65 32; Crest1 Head 0 78 18
      Crest2 Crest1 0 55 0; Crest3 Crest2 0 42 -18 0 26 -45; *Ear Head 18 78 25 24 85 25
      *Arm Chest 6 37 32; *Elbow Arm 20 37 32; *Hand Elbow 36 37 32 49 37 33; *Thigh Body 8 14 28
      *Foot Thigh 9 6 28 9 1 29; Tail Body 0 14 18 0 14 2
      """),
    .init(355, 4512, 1.6676, 0.8946, """
      Body - 0 30 0; Chest Body 0 42 10; Head Chest 0 50 20 0 50 44; Crest Head 0 80 18 0 98 18
      *Arm Chest 22 42 -6 45 42 -5; Tail Body 0 12 -8 0 3 -45
      """),
    .init(356, 1608, 1.1797, 0.9585, """
      Body - 0 35 14; Chest Body 0 52 15; Head Chest 0 65 16 0 80 18; Crest1 Head 0 90 14
      Crest2 Crest1 0 98 2 0 87 -18; *Arm Chest 22 54 14; *Hand Arm 30 56 20 42 62 26
      *Ear Arm 32 45 0 36 18 -30; *Thigh Body 15 28 16; *Foot Thigh 16 9 16 16 2 12
      """),
    .init(357, 4832, 0.3052, 1.0760, """
      Body - 0 18 -5; Chest Body 0 20 14; Neck1 Chest 0 32 21; Neck2 Neck1 0 48 27
      Head Neck2 0 64 34 0 63 48
      *Thigh Body 28 14 -8; *Foot Thigh 32 7 -10 32 2 -8; *FrontHip Chest 28 14 14
      *FrontFoot FrontHip 32 7 17 32 2 19; *Wing Chest 8 31 11 8 95 11; Tail Body 0 29 0 0 24 -46
      """),
    .init(360, 2507, 1.5747, 0.8104, """
      Body - 0 14 20; Chest Body 0 28 18; Head Chest 0 42 16 0 62 18; Crest Head 0 70 28 0 95 40
      *Arm Chest 15 54 15 46 54 16; *Thigh Body 5 9 20; *Foot Thigh 5 4 18 5 1 28; Tail1 Body 0 10 -4
      Tail2 Tail1 0 10 -22 0 10 -46
      """),
    .init(361, 2490, 0.9670, 0.8602, """
      Body - 0 18 5; Chest Body 0 35 5 0 85 5; *Thigh Body 13 12 4; *Foot Thigh 14 6 2 14 3 12
      """),
    .init(363, 1980, 1.2818, 1.1326, """
      Body - 0 35 10; Chest Body 0 50 12; Head Chest 0 65 20 0 70 45; *Ear Head 20 88 15 28 97 15
      *Arm Chest 33 22 15 46 4 15; Tail1 Body 0 10 -5; Tail2 Tail1 0 12 -30 0 42 -45
      """, turn: -90),
    .init(364, 2770, 1.7893, 2.2427, """
      Body - 0 25 -5; Chest Body 0 50 10; Head Chest 0 70 28 0 85 38; *Arm Chest 22 26 14 47 25 16
      *Crest Head 5 75 42 22 65 47; *Tail Body 6 12 -28 20 4 -46
      """),
    .init(365, 4678, 1.3957, 1.6007, """
      Body - 0 28 0; Chest Body 0 45 18; Neck Chest 0 62 28; Head Neck 0 78 30 0 88 42
      *Ear Head 16 82 18 25 70 18
      *Thigh Body 22 30 -8; *Foot Thigh 35 12 -14 42 8 -10; *FrontHip Chest 20 38 25
      *FrontKnee FrontHip 30 20 27; *FrontFoot FrontKnee 40 8 25 47 2 20; Tail Body 0 23 -25 0 24 -48
      """),
    .init(366, 1810, 1.0339, 1.0047, """
      Body - 0 15 0; Chest Body 0 30 0 0 45 3; Crest Body 0 24 -42 0 75 -30
      """),
    .init(367, 1342, 0.6784, 3.5104, """
      Body - 0 38 5; Chest Body 0 38 22; Head Chest 0 38 36 0 45 46; Jaw Head 0 22 37 0 14 47
      Crest Head 0 66 40 0 92 43
      Tail1 Body 0 38 -8; Tail2 Tail1 0 37 -18; Tail3 Tail2 0 37 -28; Tail4 Tail3 0 37 -36 0 37 -48
      """),
    .init(368, 1023, 0.2340, 2.7991, """
      Body - 0 50 12; Chest Body 0 51 22; Head Chest 0 50 32 0 48 45; Crest1 Head 0 68 34
      Crest2 Crest1 0 82 25 0 97 12
      Tail1 Body 0 49 0; Tail2 Tail1 0 49 -13; Tail3 Tail2 0 48 -26; Tail4 Tail3 0 48 -38 0 48 -47
      """),
    .init(370, 764, 0.3183, 0.9824, """
      Body - 0 50 8; Chest Body 0 50 20 0 50 42; Crest Body 0 65 -10 0 76 -40; Tail1 Body 0 35 -10 0 24 -40
      """),
    .init(371, 1200, 0.4931, 0.6737, """
      Body - 0 22 -2; Chest Body 0 38 0; Head Chest 0 52 0 0 80 5; Jaw Head 0 55 5 0 50 28
      *Arm Chest 16 42 -2 38 42 12; *Thigh Body 30 20 -3; *Foot Thigh 34 7 -5 36 2 8
      """),
    .init(372, 1036, 0.9674, 1.0002, """
      Body - 0 45 -10; Chest Body 0 48 10 0 50 35; *Thigh Body 32 24 -30; *Foot Thigh 34 10 -28 34 3 -28
      *FrontHip Chest 32 24 28; *FrontFoot FrontHip 34 10 30 34 3 31
      """),
    .init(373, 5148, 1.3298, 2.7138, """
      Body - 0 28 3; Chest Body 0 34 22; Neck1 Chest 0 48 29; Head Neck1 0 66 38 0 62 48
      *Ear Head 9 72 39 20 88 39; *Wing1 Chest 12 47 18; *Wing2 Wing1 32 78 10 48 96 15
      *Thigh Body 18 25 4; *Foot Thigh 28 8 5 30 2 7; *FrontHip Chest 16 36 23; *FrontKnee FrontHip 28 20 25
      *FrontFoot FrontKnee 32 6 27 33 2 30
      Tail1 Body 0 28 -8; Tail2 Tail1 0 28 -22; Tail3 Tail2 0 27 -36 0 27 -49
      """),
    .init(375, 1758, 1.8073, 1.2421, """
      Body - 0 60 0; Chest Body 0 75 10 0 90 25; *Arm Chest 24 60 14; *Elbow Arm 32 50 14
      *Hand Elbow 36 35 14 30 8 14
      """),
    .init(378, 2218, 1.2826, 0.6504, """
      Body - 0 35 5; Chest Body 0 60 5; Head Chest 0 80 6 0 95 7; *Arm Chest 20 65 5
      *Hand Arm 32 55 6 46 44 8; *Crest Chest 14 80 -10 14 88 -45; *Thigh Body 12 26 3
      *Foot Thigh 13 12 0 13 2 0
      """),
    .init(379, 10032, 1.2382, 0.7593, """
      Body - 0 32 -12; Chest Body 0 55 -12 0 85 -12; *Arm Chest 26 70 -12; *Elbow Arm 32 57 -8
      *Hand Elbow 43 32 15 48 15 38; *Thigh Body 10 23 -12; *Foot Thigh 12 12 -12 12 2 -12
      """),
  ]
}
