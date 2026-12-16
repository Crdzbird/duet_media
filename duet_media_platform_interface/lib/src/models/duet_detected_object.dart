/// Object categories detectable by COCO-trained TFLite models
/// (SSD MobileNet, EfficientDet-Lite, etc.).
///
/// [classId] is the raw 0-based index in the 90-slot COCO label map that
/// detection models emit. Slots removed from the original COCO taxonomy
/// (street sign, hat, shoe, ...) have no enum value and map to [unknown].
///
/// This is the single source of truth for class-id mapping - native code
/// sends raw ids and never carries label tables.
enum DuetDetectedObject {
  /// Class id not in the COCO taxonomy (or no detection).
  unknown(-1, 'unknown'),

  /// A person.
  person(0, 'person'),

  /// A bicycle.
  bicycle(1, 'bicycle'),

  /// A car.
  car(2, 'car'),

  /// A motorcycle.
  motorcycle(3, 'motorcycle'),

  /// An airplane.
  airplane(4, 'airplane'),

  /// A bus.
  bus(5, 'bus'),

  /// A train.
  train(6, 'train'),

  /// A truck.
  truck(7, 'truck'),

  /// A boat.
  boat(8, 'boat'),

  /// A traffic light.
  trafficLight(9, 'traffic light'),

  /// A fire hydrant.
  fireHydrant(10, 'fire hydrant'),

  /// A stop sign.
  stopSign(12, 'stop sign'),

  /// A parking meter.
  parkingMeter(13, 'parking meter'),

  /// A bench.
  bench(14, 'bench'),

  /// A bird.
  bird(15, 'bird'),

  /// A cat.
  cat(16, 'cat'),

  /// A dog.
  dog(17, 'dog'),

  /// A horse.
  horse(18, 'horse'),

  /// A sheep.
  sheep(19, 'sheep'),

  /// A cow.
  cow(20, 'cow'),

  /// An elephant.
  elephant(21, 'elephant'),

  /// A bear.
  bear(22, 'bear'),

  /// A zebra.
  zebra(23, 'zebra'),

  /// A giraffe.
  giraffe(24, 'giraffe'),

  /// A backpack.
  backpack(26, 'backpack'),

  /// An umbrella.
  umbrella(27, 'umbrella'),

  /// A handbag.
  handbag(30, 'handbag'),

  /// A tie.
  tie(31, 'tie'),

  /// A suitcase.
  suitcase(32, 'suitcase'),

  /// A frisbee.
  frisbee(33, 'frisbee'),

  /// Skis.
  skis(34, 'skis'),

  /// A snowboard.
  snowboard(35, 'snowboard'),

  /// A sports ball.
  sportsBall(36, 'sports ball'),

  /// A kite.
  kite(37, 'kite'),

  /// A baseball bat.
  baseballBat(38, 'baseball bat'),

  /// A baseball glove.
  baseballGlove(39, 'baseball glove'),

  /// A skateboard.
  skateboard(40, 'skateboard'),

  /// A surfboard.
  surfboard(41, 'surfboard'),

  /// A tennis racket.
  tennisRacket(42, 'tennis racket'),

  /// A bottle.
  bottle(43, 'bottle'),

  /// A wine glass.
  wineGlass(45, 'wine glass'),

  /// A cup.
  cup(46, 'cup'),

  /// A fork.
  fork(47, 'fork'),

  /// A knife.
  knife(48, 'knife'),

  /// A spoon.
  spoon(49, 'spoon'),

  /// A bowl.
  bowl(50, 'bowl'),

  /// A banana.
  banana(51, 'banana'),

  /// An apple.
  apple(52, 'apple'),

  /// A sandwich.
  sandwich(53, 'sandwich'),

  /// An orange.
  orange(54, 'orange'),

  /// Broccoli.
  broccoli(55, 'broccoli'),

  /// A carrot.
  carrot(56, 'carrot'),

  /// A hot dog.
  hotDog(57, 'hot dog'),

  /// A pizza.
  pizza(58, 'pizza'),

  /// A donut.
  donut(59, 'donut'),

  /// A cake.
  cake(60, 'cake'),

  /// A chair.
  chair(61, 'chair'),

  /// A couch.
  couch(62, 'couch'),

  /// A potted plant.
  pottedPlant(63, 'potted plant'),

  /// A bed.
  bed(64, 'bed'),

  /// A dining table.
  diningTable(66, 'dining table'),

  /// A toilet.
  toilet(69, 'toilet'),

  /// A TV.
  tv(71, 'tv'),

  /// A laptop.
  laptop(72, 'laptop'),

  /// A computer mouse.
  mouse(73, 'mouse'),

  /// A remote control.
  remote(74, 'remote'),

  /// A keyboard.
  keyboard(75, 'keyboard'),

  /// A cell phone.
  cellPhone(76, 'cell phone'),

  /// A microwave.
  microwave(77, 'microwave'),

  /// An oven.
  oven(78, 'oven'),

  /// A toaster.
  toaster(79, 'toaster'),

  /// A sink.
  sink(80, 'sink'),

  /// A refrigerator.
  refrigerator(81, 'refrigerator'),

  /// A book.
  book(83, 'book'),

  /// A clock.
  clock(84, 'clock'),

  /// A vase.
  vase(85, 'vase'),

  /// Scissors.
  scissors(86, 'scissors'),

  /// A teddy bear.
  teddyBear(87, 'teddy bear'),

  /// A hair drier.
  hairDrier(88, 'hair drier'),

  /// A toothbrush.
  toothbrush(89, 'toothbrush');

  const DuetDetectedObject(this.classId, this.label);

  /// Raw 0-based class index in the COCO 90-slot label map.
  final int classId;

  /// Human-readable label (e.g. `sports ball`).
  final String label;

  static final Map<int, DuetDetectedObject> _byClassId = {
    for (final v in values) v.classId: v,
  };

  /// Maps a raw model class id to its enum value ([unknown] for holes in
  /// the taxonomy, out-of-range ids, or null).
  static DuetDetectedObject fromClassId(int? classId) =>
      _byClassId[classId] ?? unknown;
}
