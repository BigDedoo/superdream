import Foundation

/// Drawn stand-ins for the system symbols that the game names. The shapes are this project's own, on a 24 by 24
/// grid with y downwards. Each picture is a list of steps: f fills, s strokes, k and c cut away by filling and by
/// stroking, t cuts a letter out. A number after s or c scales the stroke. Paths use M L C Q Z as in SVG, with
/// absolute coordinates, and O (circle: centre, radius), E (ellipse: centre, radii), R (rounded rectangle: x, y,
/// width, height, radius) and A (arc: centre, radius, degrees from and to).
enum Symbols {
  private static let disc = "f O 12 12 10 "
  private static let heart = "M 12 21 C 5 15.5 2 12 2 8 C 2 5 4.2 3 6.9 3 C 9.2 3 11 4.3 12 6.2 C 13 4.3 14.8 3 17.1 3 C 19.8 3 22 5 22 8 C 22 12 19 15.5 12 21 Z"
  private static let shield = "M 12 1.8 L 20.5 5 L 20.5 11.5 C 20.5 16.5 17 20.2 12 22.4 C 7 20.2 3.5 16.5 3.5 11.5 L 3.5 5 Z"
  private static let lens = "s1.2 O 10 10 7 s1.5 M 15.2 15.2 L 21.5 21.5"
  private static let back = "M 9.5 4 L 4.5 9 L 9.5 14 M 5 9 L 14.5 9 C 18 9 20 11.3 20 14 C 20 17 17.8 19 14.5 19 L 10 19"
  private static let person = "f O 12 7 4.6 f M 3 21.5 C 3 16 7 13.4 12 13.4 C 17 13.4 21 16 21 21.5 Z"
  private static let book = "M 12 6 C 9.5 4.2 5.5 3.8 2 4.6 L 2 19 C 5.5 18.2 9.5 18.6 12 20.4 C 14.5 18.6 18.5 18.2 22 19 L 22 4.6 C 18.5 3.8 14.5 4.2 12 6 Z"
  private static let drive = "f M 5 4 L 19 4 L 22 13 L 2 13 Z f R 2 14.2 20 6.8 2 k O 18.3 17.6 1.1"
  private static let pin = "M 21.5 2.5 L 14.2 21.5 L 11.2 12.8 L 2.5 9.8 Z"

  private static let pictures: [String: String] = [
    "xmark": "s1.3 M 5 5 L 19 19 M 19 5 L 5 19",
    "xmark.circle.fill": disc + "c M 8.3 8.3 L 15.7 15.7 M 15.7 8.3 L 8.3 15.7",
    "checkmark": "s1.3 M 4 13 L 9.5 19 L 20 4.5",
    "checkmark.circle.fill": disc + "c M 7.2 12.6 L 10.7 16.2 L 16.9 8.2",
    "checkmark.seal.fill":
      "f M 12 1.5 L 14.9 3.9 L 18.7 3.6 L 19.6 7.3 L 22.8 9.3 L 21.4 12.8 L 22.8 16.2 L 19.6 18.2 L 18.7 21.9 L 14.9 21.6 L 12 24 L 9.1 21.6 L 5.3 21.9 L 4.4 18.2 L 1.2 16.2 L 2.6 12.8 L 1.2 9.3 L 4.4 7.3 L 5.3 3.6 L 9.1 3.9 Z c M 7.5 13 L 11 16.8 L 16.5 8.8",
    "plus": "s1.3 M 12 4 L 12 20 M 4 12 L 20 12",
    "minus": "s1.3 M 4 12 L 20 12",
    "plus.circle.fill": disc + "c M 12 7 L 12 17 M 7 12 L 17 12",
    "minus.circle.fill": disc + "c M 7 12 L 17 12",
    "magnifyingglass": lens,
    "plus.magnifyingglass": lens + " s M 10 7 L 10 13 M 7 10 L 13 10",
    "minus.magnifyingglass": lens + " s M 7 10 L 13 10",
    "info.circle": "s O 12 12 9.5 f O 12 7.3 1.4 s M 10.3 11 L 12.3 11 L 12.3 17 M 9.8 17 L 14.6 17",
    "nosign": "s1.2 O 12 12 9.3 M 5.5 5.5 L 18.5 18.5",
    "exclamationmark.triangle.fill": "f M 12 2.2 C 12.9 2.2 13.4 2.7 13.8 3.4 L 22.6 18.8 C 23.4 20.3 22.5 21.6 21 21.6 L 3 21.6 C 1.5 21.6 .6 20.3 1.4 18.8 L 10.2 3.4 C 10.6 2.7 11.1 2.2 12 2.2 Z c M 12 8.5 L 12 14 k O 12 17.7 1.35",

    "chevron.up": "s1.35 M 3.5 16 L 12 7.5 L 20.5 16", "chevron.down": "s1.35 M 3.5 8 L 12 16.5 L 20.5 8",
    "chevron.left": "s1.35 M 15.5 3.5 L 7 12 L 15.5 20.5", "chevron.right": "s1.35 M 8.5 3.5 L 17 12 L 8.5 20.5",
    "chevron.up.2": "s1.3 M 4 12 L 12 4.5 L 20 12 M 4 20 L 12 12.5 L 20 20",
    "chevron.down.2": "s1.3 M 4 4 L 12 11.5 L 20 4 M 4 12 L 12 19.5 L 20 12",
    "chevron.forward.2": "s1.3 M 4 4 L 11.5 12 L 4 20 M 12 4 L 19.5 12 L 12 20",
    "chevron.down.circle.fill": disc + "c M 7.3 10.2 L 12 14.9 L 16.7 10.2",
    "chevron.up.circle.fill": disc + "c M 7.3 13.8 L 12 9.1 L 16.7 13.8",
    "chevron.left.circle.fill": disc + "c M 13.8 7.3 L 9.1 12 L 13.8 16.7",
    "chevron.right.circle.fill": disc + "c M 10.2 7.3 L 14.9 12 L 10.2 16.7",

    "arrow.up": "s1.25 M 12 21 L 12 4 M 5 11 L 12 4 L 19 11", "arrow.down": "s1.25 M 12 3 L 12 20 M 5 13 L 12 20 L 19 13",
    "arrow.left": "s1.25 M 21 12 L 4 12 M 11 5 L 4 12 L 11 19", "arrow.right": "s1.25 M 3 12 L 20 12 M 13 5 L 20 12 L 13 19",
    "arrow.up.forward": "s1.25 M 5 19 L 18.5 5.5 M 8 5 L 19 5 L 19 16",
    "arrow.down.backward": "s1.25 M 19 5 L 5.5 18.5 M 5 8 L 5 19 L 16 19",
    "arrow.down.to.line": "s1.2 M 12 2.5 L 12 16 M 6 10.5 L 12 16.5 L 18 10.5 M 4 21 L 20 21",
    "arrow.up.to.line": "s1.2 M 12 21.5 L 12 8 M 6 13.5 L 12 7.5 L 18 13.5 M 4 3 L 20 3",
    "arrow.right.to.line.compact": "s1.2 M 2.5 12 L 15.5 12 M 10 6 L 16 12 L 10 18 M 20.5 5 L 20.5 19",
    "arrow.up.arrow.down": "s1.2 M 7 20 L 7 4.5 M 2.5 9 L 7 4.5 L 11.5 9 M 17 4 L 17 19.5 M 12.5 15 L 17 19.5 L 21.5 15",
    "arrow.turn.up.right": "s1.25 M 5 20 L 5 13 C 5 10 6.5 8.5 9.5 8.5 L 19 8.5 M 14 3.5 L 19.3 8.5 L 14 13.5",
    "arrow.uturn.backward": "s1.25 " + back,
    "arrow.uturn.backward.circle": "s O 12 12 10 s M 9.5 6.8 L 6.5 9.8 L 9.5 12.8 M 7 9.8 L 13.5 9.8 C 15.7 9.8 17 11.2 17 13 C 17 14.8 15.7 16.2 13.5 16.2 L 10.5 16.2",
    "arrow.uturn.backward.circle.fill": disc + "c M 9.5 6.8 L 6.5 9.8 L 9.5 12.8 M 7 9.8 L 13.5 9.8 C 15.7 9.8 17 11.2 17 13 C 17 14.8 15.7 16.2 13.5 16.2 L 10.5 16.2",
    "arrow.counterclockwise": "s1.2 A 12 13 8.5 -110 200 f M 11.6 .8 L 11.6 9 L 5.2 4.9 Z",
    "clock.arrow.circlepath": "s A 12.5 12.5 9 -150 165 f M 1 9 L 8.5 9 L 4.2 14.2 Z s M 12.5 7.5 L 12.5 13 L 16.3 15.2",
    "arrow.triangle.2.circlepath": "s1.1 A 12 12 8.3 195 320 A 12 12 8.3 15 140 f M 21.8 2.8 L 21.3 10 L 15.2 7.2 Z f M 2.2 21.2 L 2.7 14 L 8.8 16.8 Z",
    "arrow.triangle.swap": "s1.1 M 7 20.5 L 7 8 C 7 2.8 14 2.8 12 9 L 11.8 15 C 10.5 21.2 17 21.2 17 16 L 17 7 f M 17 2 L 20.8 8.2 L 13.2 8.2 Z f M 7 22.5 L 3.2 16.3 L 10.8 16.3 Z",
    "square.and.arrow.down.fill": "f M 4.5 8.5 L 19.5 8.5 C 20.9 8.5 22 9.6 22 11 L 22 20 C 22 21.4 20.9 22.5 19.5 22.5 L 4.5 22.5 C 3.1 22.5 2 21.4 2 20 L 2 11 C 2 9.6 3.1 8.5 4.5 8.5 Z s M 12 1.5 L 12 8 c M 12 8 L 12 17 M 8 13.5 L 12 17.5 L 16 13.5",

    "circle.fill": disc, "square.fill": "f R 2.5 2.5 19 19 3.2", "stop.fill": "f R 3.5 3.5 17 17 2.6",
    "diamond.fill": "f M 12 1.5 L 22.5 12 L 12 22.5 L 1.5 12 Z",
    "circle.circle.fill": disc + "c O 12 12 5.8", "circle.inset.filled": "s O 12 12 9.3 f O 12 12 6",
    "circle.lefthalf.filled": "s O 12 12 9.3 f M 12 2.7 C 6.9 2.7 2.7 6.9 2.7 12 C 2.7 17.1 6.9 21.3 12 21.3 Z",
    "circle.hexagongrid.fill": "f O 12 12 3 O 12 4.6 3 O 12 19.4 3 O 5.6 8.3 3 O 18.4 8.3 3 O 5.6 15.7 3 O 18.4 15.7 3",
    "square.grid.3x3.fill": "f R 2 2 6 6 1.3 R 9 2 6 6 1.3 R 16 2 6 6 1.3 R 2 9 6 6 1.3 R 9 9 6 6 1.3 R 16 9 6 6 1.3 R 2 16 6 6 1.3 R 9 16 6 6 1.3 R 16 16 6 6 1.3",
    "star.fill": "f M 12 1.2 L 15.1 8.3 L 22.8 9.1 L 17 14.2 L 18.7 21.8 L 12 17.8 L 5.3 21.8 L 7 14.2 L 1.2 9.1 L 8.9 8.3 Z",
    "sparkles": "f M 9 5 C 10 10 11.5 11.5 16.5 12.5 C 11.5 13.5 10 15 9 20 C 8 15 6.5 13.5 1.5 12.5 C 6.5 11.5 8 10 9 5 Z M 18.5 1.5 C 19 4.2 19.8 5 22.5 5.5 C 19.8 6 19 6.8 18.5 9.5 C 18 6.8 17.2 6 14.5 5.5 C 17.2 5 18 4.2 18.5 1.5 Z M 18 15 C 18.4 17.2 19 17.8 21.2 18.2 C 19 18.6 18.4 19.2 18 21.4 C 17.6 19.2 17 18.6 14.8 18.2 C 17 17.8 17.6 17.2 18 15 Z",
    "burst.fill": "f M 12 .8 L 14.1 6.2 L 18.6 2.6 L 17.8 8.3 L 23.4 7.6 L 19 12 L 23.4 16.4 L 17.8 15.7 L 18.6 21.4 L 14.1 17.8 L 12 23.2 L 9.9 17.8 L 5.4 21.4 L 6.2 15.7 L .6 16.4 L 5 12 L .6 7.6 L 6.2 8.3 L 5.4 2.6 L 9.9 6.2 Z",
    "heart.fill": "f " + heart, "suit.heart.fill": "f " + heart,
    "shield.fill": "f " + shield, "shield.lefthalf.filled": "s " + shield + " f M 12 1.8 L 12 22.4 C 7 20.2 3.5 16.5 3.5 11.5 L 3.5 5 Z",
    "line.3.horizontal": "s1.2 M 3 6 L 21 6 M 3 12 L 21 12 M 3 18 L 21 18",
    "list.bullet": "f O 3.6 5.5 1.7 O 3.6 12 1.7 O 3.6 18.5 1.7 s1.1 M 9 5.5 L 21.5 5.5 M 9 12 L 21.5 12 M 9 18.5 L 21.5 18.5",
    "list.bullet.rectangle.fill": "f R 1.5 3.5 21 17 3 k O 6 8.2 1.1 O 6 12 1.1 O 6 15.8 1.1 c.75 M 9.5 8.2 L 18.5 8.2 M 9.5 12 L 18.5 12 M 9.5 15.8 L 18.5 15.8",
    "slider.horizontal.3": "s1 M 2 5 L 22 5 M 2 12 L 22 12 M 2 19 L 22 19 c2.4 O 16 5 1.2 O 7 12 1.2 O 14 19 1.2 f O 16 5 2.8 O 7 12 2.8 O 14 19 2.8",
    "chart.bar.fill": "f R 2.5 13 5 8.5 1.2 R 9.5 8 5 13.5 1.2 R 16.5 2.5 5 19 1.2",
    "textformat.abc": "s1 M 1.5 17 L 5 7 L 8.5 17 M 2.7 13.8 L 7.3 13.8 M 11 7 L 11 17 L 13 17 C 16.3 17 16.3 12 13 12 L 11 12 M 13 12 C 15.7 12 15.7 7 13 7 L 11 7 M 22.5 8.5 C 20.5 6.2 17.8 7.5 17.8 12 C 17.8 16.5 20.5 17.8 22.5 15.5",

    "bolt.fill": "f M 14.5 1 L 3.5 13.8 L 10.6 13.8 L 8.8 23 L 20.5 9.6 L 13 9.6 Z",
    "flame.fill": "f M 12.5 1 C 13.5 5 19.5 8 19.5 14.5 C 19.5 19.5 16.3 23 12 23 C 7.7 23 4.5 19.7 4.5 15.2 C 4.5 11.8 6.3 9.8 7.8 7.8 C 8.2 9.6 8.8 10.6 10 11.2 C 9.6 7 10.2 3.5 12.5 1 Z k M 12.2 13.5 C 13 15.5 15.3 16 15.3 18.3 C 15.3 20 13.9 21.2 12.1 21.2 C 10.3 21.2 8.9 20 8.9 18.2 C 8.9 16.3 11.3 15.8 12.2 13.5 Z",
    "drop.fill": "f M 12 1.2 C 15 6.3 19.3 10.5 19.3 15.3 C 19.3 19.6 16.2 22.8 12 22.8 C 7.8 22.8 4.7 19.6 4.7 15.3 C 4.7 10.5 9 6.3 12 1.2 Z",
    "leaf.fill": "f M 21.8 3 C 23.5 13.5 18.5 19.8 11.5 19.8 C 8.8 19.8 6.8 19 5.5 17.6 C 4.5 18.8 3.7 20.2 3.2 21.8 L 1.3 21 C 3.2 15.5 7.5 11.8 13.8 10.2 C 8.9 10.6 5.3 12.4 3 15 C 1.7 8 6.5 4.8 12.5 5 C 16 5.2 19.3 5.2 21.8 3 Z",
    "moon.zzz.fill": "f M 10 5 C 5 6.3 2 10 2 14.3 C 2 19 5.8 22.5 10.5 22.5 C 15 22.5 18.3 19.8 19.5 16 C 13 18.3 7.5 12.5 10 5 Z s.85 M 12.5 7.5 L 16.5 7.5 L 12.5 12 L 16.5 12 M 18 2 L 22 2 L 18 6.5 L 22 6.5",
    "sun.max.fill": "f O 12 12 5 s1.1 M 12 1.5 L 12 3.8 M 12 20.2 L 12 22.5 M 1.5 12 L 3.8 12 M 20.2 12 L 22.5 12 M 4.6 4.6 L 6.2 6.2 M 17.8 17.8 L 19.4 19.4 M 4.6 19.4 L 6.2 17.8 M 17.8 6.2 L 19.4 4.6",
    "mountain.2.fill": "f M .8 20 L 8.3 6.8 L 11.3 12 L 15 4.5 L 23.2 20 Z c.7 M 11.3 12 L 15.5 20",
    "pawprint.fill": "f M 12 11.5 C 15.5 11.5 18.5 15.8 18.5 18.8 C 18.5 21 16.9 21.9 15 21.5 C 12.8 21 11.2 21 9 21.5 C 7.1 21.9 5.5 21 5.5 18.8 C 5.5 15.8 8.5 11.5 12 11.5 Z E 8.7 5.3 2.2 3 E 15.3 5.3 2.2 3 E 3.7 10.8 2.1 2.8 E 20.3 10.8 2.1 2.8",
    "bird.fill": "f M 2 9.5 L 5.2 8 C 5.8 5 8 3.3 10.7 3.3 C 13.8 3.3 15.8 5.5 16 8.5 L 22.5 18 L 16.5 17.3 C 15 18.8 13.2 19.6 11.5 19.7 L 11.5 22.5 L 10 22.5 L 10 19.7 C 6.7 19.2 4.7 16.5 4.7 13 L 4.7 11 Z k O 9.3 7.5 1",
    "eye.fill": "f M 12 4.5 C 17.5 4.5 21.3 8.3 23.2 12 C 21.3 15.7 17.5 19.5 12 19.5 C 6.5 19.5 2.7 15.7 .8 12 C 2.7 8.3 6.5 4.5 12 4.5 Z k O 12 12 5 f O 12 12 3",
    "music.note": "f E 7.5 18.5 4 3.3 f M 9.3 18.5 L 9.3 3.5 L 19 1.2 L 19 6.5 L 11.5 8.3 L 11.5 18.5 Z",
    "phone.fill": "f M 5 1.8 C 6.3 1 7.8 1.4 8.6 2.7 L 10.3 5.8 C 11 7 10.7 8.3 9.7 9.1 L 8.4 10.2 C 9.6 12.6 11.4 14.4 13.8 15.6 L 14.9 14.3 C 15.7 13.3 17 13 18.2 13.7 L 21.3 15.4 C 22.6 16.2 23 17.7 22.2 19 C 20.8 21.4 18.6 22.6 16.3 22 C 9 20 4 15 2 7.7 C 1.4 5.4 2.6 3.2 5 1.8 Z",
    "envelope.fill": "f R 1.5 4 21 16 2.6 c.8 M 2.3 6 L 12 13.5 L 21.7 6",
    "envelope.open.fill": "f M 12 1.3 L 21 7 C 22 7.7 22.5 8.5 22.5 9.7 L 22.5 20 C 22.5 21.5 21.5 22.5 20 22.5 L 4 22.5 C 2.5 22.5 1.5 21.5 1.5 20 L 1.5 9.7 C 1.5 8.5 2 7.7 3 7 Z c.8 M 2.3 10.5 L 12 16.5 L 21.7 10.5",
    "bag.fill": "s1 M 8 9 L 8 6 C 8 3.3 9.7 1.8 12 1.8 C 14.3 1.8 16 3.3 16 6 L 16 9 f M 4.5 7 L 19.5 7 L 20.7 20 C 20.8 21.6 19.8 22.7 18.2 22.7 L 5.8 22.7 C 4.2 22.7 3.2 21.6 3.3 20 Z",
    "backpack.fill": "s1 M 9 5 L 9 3.3 C 9 1 15 1 15 3.3 L 15 5 f M 9 4 L 15 4 C 18.5 4 20 6.5 20 9.5 L 20 20 C 20 21.7 19.1 22.6 17.4 22.6 L 6.6 22.6 C 4.9 22.6 4 21.7 4 20 L 4 9.5 C 4 6.5 5.5 4 9 4 Z c.7 M 8.5 8 L 15.5 8 M 7 22 L 7 14.5 L 17 14.5 L 17 22 M 12 14.5 L 12 17.5 f R 1 11.5 2.2 8.5 1.1 R 20.8 11.5 2.2 8.5 1.1",
    "lock.fill": "s1.1 M 7.5 11 L 7.5 7 C 7.5 3.8 9.3 2 12 2 C 14.7 2 16.5 3.8 16.5 7 L 16.5 11 f R 4 10 16 12.5 2.6",
    "key.fill": "f O 7.5 7.5 5.8 f M 10 12.8 L 12.8 10 L 22.5 19.7 L 22.5 22.5 L 18.7 22.5 L 18.7 20 L 16.3 20 L 16.3 17.5 L 14 17.5 Z k O 6 6 1.8",
    "tag.fill": "f M 2 4 C 2 2.8 2.8 2 4 2 L 11.3 2 C 12.2 2 12.8 2.3 13.4 2.9 L 21.6 11.1 C 22.6 12.1 22.6 13.3 21.6 14.3 L 14.3 21.6 C 13.3 22.6 12.1 22.6 11.1 21.6 L 2.9 13.4 C 2.3 12.8 2 12.2 2 11.3 Z k O 7 7 1.9",
    "trash.fill": "f M 4 7 L 20 7 L 18.8 20.3 C 18.7 21.8 17.7 22.7 16.2 22.7 L 7.8 22.7 C 6.3 22.7 5.3 21.8 5.2 20.3 Z c.7 M 9 10.5 L 9.4 19 M 12 10.5 L 12 19 M 15 10.5 L 14.6 19 s1 M 3 4.6 L 21 4.6 M 9 4 L 9 2 L 15 2 L 15 4",
    "map.fill": "f M 1.5 5.5 L 7.7 2.5 L 7.7 18.5 L 1.5 21.5 Z M 9 2.5 L 15 5.5 L 15 21.5 L 9 18.5 Z M 16.3 5.5 L 22.5 2.5 L 22.5 18.5 L 16.3 21.5 Z",
    "mappin.circle.fill": disc + "k O 12 8.5 3 c.8 M 12 11 L 12 18",
    "location.fill": "f " + pin, "location.north.fill": "f M 12 1.5 L 20 21.5 L 12 17 L 4 21.5 Z",
    "location.north.circle.fill": disc + "k M 12 5 L 16.7 17 L 12 14.4 L 7.3 17 Z",
    "house.fill": "f M 12 2 L 23 11.5 L 20.5 13 L 20.5 20 C 20.5 21.3 19.8 22 18.5 22 L 14.7 22 L 14.7 15 L 9.3 15 L 9.3 22 L 5.5 22 C 4.2 22 3.5 21.3 3.5 20 L 3.5 13 L 1 11.5 Z",
    "storefront.fill": "f M 4.5 2.5 L 19.5 2.5 L 22.8 9 C 22.8 11.2 21.3 12.3 19.5 12.3 C 17.7 12.3 16.5 11.3 16 10.3 C 15.3 11.5 13.8 12.3 12 12.3 C 10.2 12.3 8.7 11.5 8 10.3 C 7.5 11.3 6.3 12.3 4.5 12.3 C 2.7 12.3 1.2 11.2 1.2 9 Z M 3 13.6 C 5 14 6.8 13.5 8 12.6 C 10 14 14 14 16 12.6 C 17.2 13.5 19 14 21 13.6 L 21 20 C 21 21.3 20.3 22 19 22 L 5 22 C 3.7 22 3 21.3 3 20 Z k R 6 15.5 6 4 .6 R 14.5 15.5 3.8 6.5 .6",
    "cart.fill": "s1 M 1.5 3 L 4.6 3 L 7 16.5 L 19.5 16.5 f M 5.6 5 L 22.5 5 L 20.6 13 C 20.4 14 19.8 14.5 18.8 14.5 L 7.2 14.5 Z O 8.8 20.3 2 O 17.5 20.3 2",
    "gift.fill": "f R 1.8 7 9.4 4.5 1.2 R 12.8 7 9.4 4.5 1.2 M 3 12.9 L 11.2 12.9 L 11.2 22.5 L 5.2 22.5 C 3.8 22.5 3 21.7 3 20.3 Z M 12.8 12.9 L 21 12.9 L 21 20.3 C 21 21.7 20.2 22.5 18.8 22.5 L 12.8 22.5 Z s1 M 12 7 C 11 3 9 1.8 7.3 1.9 C 4.8 2.1 4.6 6.5 8 6.7 L 16 6.7 C 19.4 6.5 19.2 2.1 16.7 1.9 C 15 1.8 13 3 12 7",
    "shippingbox.fill": "f M 11.2 10.9 L 11.2 22.8 L 2.9 18.5 C 2.1 18.1 1.8 17.6 1.8 16.7 L 1.8 6.3 Z M 12.8 10.9 L 12.8 22.8 L 21.1 18.5 C 21.9 18.1 22.2 17.6 22.2 16.7 L 22.2 6.3 Z M 2.7 5 L 7.1 2.7 L 16.6 7.5 L 12 9.7 Z M 8.7 1.9 L 11 .9 C 11.7 .6 12.3 .6 13 .9 L 21.3 5 L 18.1 6.7 Z",
    "externaldrive.fill": drive,
    "externaldrive.connected.to.line.below.fill": "f M 5.5 1.5 L 18.5 1.5 L 21 8.5 L 3 8.5 Z f R 3 9.5 18 5.5 1.8 k O 17.8 12.2 1 s.9 M 12 15 L 12 18 M 2 20.5 L 9.3 20.5 M 14.7 20.5 L 22 20.5 O 12 20.5 2.3",
    "gamecontroller.fill": "f M 7.5 5 L 16.5 5 C 19.5 5 20.8 6.8 21.6 9.8 L 23 16 C 23.5 18.5 22.4 20 20.6 20 C 19.4 20 18.5 19.5 17.6 18.3 L 16 16 L 8 16 L 6.4 18.3 C 5.5 19.5 4.6 20 3.4 20 C 1.6 20 .5 18.5 1 16 L 2.4 9.8 C 3.2 6.8 4.5 5 7.5 5 Z c.75 M 7.8 7.8 L 7.8 13 M 5.2 10.4 L 10.4 10.4 k O 15.3 11.8 1.25 O 18 9.2 1.25",
    "person.fill": person, "person.crop.circle.fill": disc + "k O 12 9.3 3.7 M 5.3 18.3 C 6.3 15.6 8.9 14.3 12 14.3 C 15.1 14.3 17.7 15.6 18.7 18.3 C 15 22.4 9 22.4 5.3 18.3 Z",
    "person.text.rectangle.fill": "f R 1 4 22 16 2.8 k O 7.5 9.7 2.3 M 3.5 16.5 C 3.8 14 5.3 12.9 7.5 12.9 C 9.7 12.9 11.2 14 11.5 16.5 Z c.7 M 14 9 L 20 9 M 14 12 L 20 12 M 14 15 L 18 15",
    "figure.walk": "f O 12.8 3.2 2.3 s1.15 M 12 7.5 L 11 14 L 14 17.5 L 15 22.5 M 11 14 L 9.8 18 L 6.8 22.5 M 7.5 12.5 L 8.7 9 L 12 7.5 L 14.7 10.7 L 17.5 12",
    "figure.run": "f O 15.5 3.3 2.3 s1.15 M 13.3 7.3 L 10.3 13.5 L 14.3 16.3 L 13.3 22 M 10.3 13.5 L 8.3 17.5 L 3 18.3 M 5.5 10.5 L 8 7 L 13.3 7.3 L 15.5 11 L 19.5 11",
    "book.fill": "f " + book + " c.7 M 12 6.5 L 12 20",
    "book.closed.fill": "f M 7 1.8 L 19.5 1.8 L 19.5 17 L 7.5 17 C 6 17 6 20.5 7.5 20.5 L 19.5 20.5 L 19.5 22.3 L 7 22.3 C 5 22.3 4 20.8 4 19 L 4 4.8 C 4 2.9 5.1 1.8 7 1.8 Z c.6 M 7.3 2 L 7.3 16.5",
    "book.closed": "s M 19 16.8 L 7.3 16.8 C 4 16.8 4 21.5 7.3 21.5 L 19 21.5 L 19 2.5 L 7.5 2.5 C 5.8 2.5 4.8 3.5 4.8 5.2 L 4.8 19 M 8.3 2.5 L 8.3 16.8",
    "bookmark.fill": "f M 7 1.8 L 17 1.8 C 18.6 1.8 19.5 2.7 19.5 4.3 L 19.5 22.3 L 12 16.3 L 4.5 22.3 L 4.5 4.3 C 4.5 2.7 5.4 1.8 7 1.8 Z",
    "bookmark.slash.fill": "f M 7 1.8 L 17 1.8 C 18.6 1.8 19.5 2.7 19.5 4.3 L 19.5 22.3 L 12 16.3 L 4.5 22.3 L 4.5 4.3 C 4.5 2.7 5.4 1.8 7 1.8 Z c2.4 M 2 3 L 22 21 s1 M 2 3 L 22 21",
    "hammer.fill": "f M 3 7.5 C 5.5 3.5 9.5 2 14 3.5 L 11.8 6.5 L 13.8 8.7 L 9.2 13.2 L 6.8 10.8 L 5 11.5 Z M 14.6 9.7 L 22.3 18 C 23.3 19.2 20.5 22.3 19 21.2 L 10.4 14 Z",
    "eraser.fill": "f M 14.5 3 C 15.4 2.1 16.6 2.1 17.5 3 L 21.9 7.4 C 22.8 8.3 22.8 9.5 21.9 10.4 L 16.6 15.7 L 9.2 8.3 Z M 8.1 9.4 L 15.5 16.8 L 11.7 20.6 L 7 20.6 L 2.6 16.3 C 1.7 15.4 1.7 14.6 2.6 14.9 Z s.9 M 11 21.3 L 21.5 21.3",
    "paintpalette.fill": "f M 12 2.5 C 18 2.5 22.5 6 22.5 10.7 C 22.5 14.3 19.8 16 17 15.8 C 14.5 15.6 13.6 16.8 14.4 18.5 C 15.3 20.4 14.3 21.8 12 21.8 C 6 21.8 1.5 17.6 1.5 12 C 1.5 6.5 6 2.5 12 2.5 Z k O 6.2 12.2 1.7 O 8.6 7.3 1.7 O 14 6.2 1.7 O 18.3 9.5 1.7",
    "lightbulb.fill": "f M 12 1.2 C 16.3 1.2 19.3 4.2 19.3 8.1 C 19.3 12 16 13.4 15.6 17 L 8.4 17 C 8 13.4 4.7 12 4.7 8.1 C 4.7 4.2 7.7 1.2 12 1.2 Z R 8.4 18.3 7.2 1.7 .8 M 9.5 21 L 14.5 21 C 14.2 22.6 13.3 23.2 12 23.2 C 10.7 23.2 9.8 22.6 9.5 21 Z",
    "pills.fill": "f M 3 9.5 C .8 6.9 1 4.4 2.8 2.8 C 4.6 1 7.3 1.2 9.3 3.3 L 12.3 6.3 L 6 12.5 Z M 13.3 7.4 L 15.2 9.3 C 12 10 10 12.3 9.6 15.9 L 7.1 13.6 Z M 10.8 15.5 L 22.6 15.5 C 22 11.8 19.5 10.3 16.7 10.3 C 13.8 10.3 11.3 12 10.8 15.5 Z M 10.8 17.3 L 22.6 17.3 C 22 21 19.5 22.5 16.7 22.5 C 13.8 22.5 11.3 21 10.8 17.3 Z",
    "dumbbell.fill": "f R 4.6 5 4 14 1.6 R 15.4 5 4 14 1.6 R 1 8 2.8 8 1.3 R 20.2 8 2.8 8 1.3 R 8 10.6 8 2.8 .5",
    "flag.checkered": "s1 M 4 1.8 L 4 22.5 M 4 3.5 L 21 3.5 L 21 14.5 L 4 14.5 f M 4 3.5 L 8.2 3.5 L 8.2 7.2 L 4 7.2 Z M 12.5 3.5 L 16.7 3.5 L 16.7 7.2 L 12.5 7.2 Z M 8.2 7.2 L 12.5 7.2 L 12.5 10.9 L 8.2 10.9 Z M 16.7 7.2 L 21 7.2 L 21 10.9 L 16.7 10.9 Z M 4 10.9 L 8.2 10.9 L 8.2 14.5 L 4 14.5 Z M 12.5 10.9 L 16.7 10.9 L 16.7 14.5 L 12.5 14.5 Z",
    "forward.fill": "f M 1.5 5.5 C 1.5 4.3 2.6 3.9 3.5 4.5 L 11.5 10.7 L 11.5 5.5 C 11.5 4.3 12.6 3.9 13.5 4.5 L 22.3 11.2 C 22.9 11.7 22.9 12.3 22.3 12.8 L 13.5 19.5 C 12.6 20.1 11.5 19.7 11.5 18.5 L 11.5 13.3 L 3.5 19.5 C 2.6 20.1 1.5 19.7 1.5 18.5 Z",
    "play.fill": "f M 4.5 3.5 C 4.5 2.2 5.7 1.7 6.8 2.3 L 20.5 10.8 C 21.5 11.4 21.5 12.6 20.5 13.2 L 6.8 21.7 C 5.7 22.3 4.5 21.8 4.5 20.5 Z",
    "play.rectangle.fill": "f R 1 3.5 22 17 3 k M 9 7.5 L 16.8 12 L 9 16.5 Z",
    "chair.fill": "f R 6 1.5 12 10 2.2 R 4 12.8 16 3.6 1.5 s1.1 M 6 16 L 5.2 22 M 18 16 L 18.8 22",
    "chair": "s1.1 R 6 2 12 9.5 2 R 4.5 13 15 3 1.2 M 6 16 L 5.2 22 M 18 16 L 18.8 22",
    "table.furniture": "s1.1 M 2 7 L 22 7 M 4.5 7 L 4.5 20.5 M 19.5 7 L 19.5 20.5 M 4.5 11.3 L 19.5 11.3",
    "opticaldisc": "s1.1 O 12 12 9.5 O 12 12 3.2 s.8 A 12 12 6.3 200 250 A 12 12 6.3 20 70",
    "photo": "s1.1 R 2 4 20 16 2.5 M 2.5 16.5 L 8 11 L 12.5 15.5 L 16 12 L 21.5 17.5 f O 8 8.5 1.7",
  ]
  private static let same = [
    "chevron.forward": "chevron.right", "chevron.backward": "chevron.left", "chevron.forward.circle.fill": "chevron.right.circle.fill",
    "arrow.forward": "arrow.right", "arrow.backward": "arrow.left", "arrow.up.right": "arrow.up.forward", "arrow.down.left": "arrow.down.backward",
  ]

  static func source(_ name: String) -> String? {
    if let p = pictures[same[name] ?? name] { return p }
    let parts = name.split(separator: ".")
    guard parts.count >= 2, parts[0].count == 1, parts[1] == "circle" else { return nil }
    if parts.count == 2 { return "s O 12 12 9.5 w \(parts[0].uppercased())" }
    return parts.count == 3 && parts[2] == "fill" ? disc + "t \(parts[0].uppercased())" : nil
  }

  struct Step { var kind: Character, width: CGFloat, path: CGPath, letter: String? }
  nonisolated(unsafe) private static var parsed = [String: [Step]]()
  private static let lock = NSLock()

  static func steps(_ name: String) -> [Step]? {
    lock.lock()
    defer { lock.unlock() }
    if let s = parsed[name] { return s }
    guard let text = source(name) else { return nil }
    let s = parse(text)
    parsed[name] = s
    return s
  }
  private static func parse(_ text: String) -> [Step] {
    var out = [Step](), path = CGMutablePath(), kind: Character = "f", width: CGFloat = 1, letter: String?
    func end() {
      if !path.isEmpty || letter != nil { out.append(Step(kind: kind, width: width, path: path, letter: letter)) }
      (path, letter) = (CGMutablePath(), nil)
    }
    let words = text.split(separator: " ")
    var i = 0
    func n() -> CGFloat { i += 1; return CGFloat(Double(words[i])!) }
    func p() -> CGPoint { let x = n(); return CGPoint(x: x, y: n()) }
    while i < words.count {
      let w = words[i]
      switch w.first! {
      case "f", "s", "k", "c":
        end()
        kind = w.first!
        width = w.count > 1 ? CGFloat(Double(w.dropFirst())!) : 1
      case "t", "w":
        end()
        kind = w.first!
        i += 1
        letter = String(words[i])
      case "M": path.move(to: p())
      case "L": path.addLine(to: p())
      case "Q": let a = p(); path.addQuadCurve(to: p(), control: a)
      case "C": let a = p(), b = p(); path.addCurve(to: p(), control1: a, control2: b)
      case "Z": path.closeSubpath()
      case "O": let c = p(), r = n(); path.addEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
      case "E": let c = p(), a = n(), b = n(); path.addEllipse(in: CGRect(x: c.x - a, y: c.y - b, width: 2 * a, height: 2 * b))
      case "R": let o = p(), s = p(), r = n(); path.addRoundedRect(in: CGRect(x: o.x, y: o.y, width: s.x, height: s.y), cornerWidth: r, cornerHeight: r)
      case "A":
        let c = p(), r = n(), a = n() * .pi / 180, b = n() * .pi / 180
        path.move(to: CGPoint(x: c.x + r * cos(a), y: c.y + r * sin(a)))
        path.addArc(center: c, radius: r, startAngle: a, endAngle: b, clockwise: false)
      default: assertionFailure("Bad symbol step \(w)")
      }
      i += 1
    }
    end()
    return out
  }

  /// The width of a stroke on the grid for each weight.
  static func stroke(_ w: UIFont.Weight) -> CGFloat { 1.75 + max(-0.7, w.rawValue) * 2 }

  /// The part of the grid that a symbol covers, full height and as wide as it needs.
  static func box(_ steps: [Step], _ weight: UIFont.Weight) -> CGRect {
    var r = CGRect.null
    for s in steps where s.kind == "f" || s.kind == "s" {
      r = r.union(s.path.boundingBoxOfPath.insetBy(dx: s.kind == "s" ? -stroke(weight) * s.width / 2 : 0, dy: 0))
    }
    return CGRect(x: r.minX - 0.6, y: 0, width: r.width + 1.2, height: 24)
  }

  /// Draws in the current coordinates, which are the grid's.
  static func draw(_ steps: [Step], _ weight: UIFont.Weight, _ colour: CGColor, in c: CGContext) {
    c.beginTransparencyLayer(auxiliaryInfo: nil)
    c.setLineCap(.round)
    c.setLineJoin(.round)
    c.setFillColor(colour.copy(alpha: 1)!)
    c.setStrokeColor(colour.copy(alpha: 1)!)
    for s in steps {
      c.setBlendMode("kct".contains(s.kind) ? .destinationOut : .normal)
      switch s.kind {
      case "f", "k":
        c.addPath(s.path)
        c.fillPath()
      case "s", "c":
        c.setLineWidth(stroke(weight) * s.width)
        c.addPath(s.path)
        c.strokePath()
      default:
        let font = UIFont(descriptor: UIFont.systemFont(ofSize: 13, weight: weight.rawValue < 0.3 ? .semibold : .heavy).fontDescriptor.withDesign(.rounded)!, size: 13)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: s.letter!, attributes: [
          .font: font, NSAttributedString.Key(kCTForegroundColorAttributeName): colour.copy(alpha: 1)!,
        ]))
        let w = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        c.textMatrix = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 12 - w / 2, ty: 12 + font.capHeight / 2)
        CTLineDraw(line, c)
      }
    }
    c.setBlendMode(.normal)
    c.endTransparencyLayer()
  }
}
