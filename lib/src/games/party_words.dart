// VALOWISH 46.0: the prompts, answers, questions and words of the party games.

/// "_" is where the answer goes.
const kCardPrompts = [
  'The real reason I lost that round: _.', 'My new ranked strategy is _.', 'Nothing says romance like _.', 'The secret ingredient in grandma\'s soup is _.', 'I got kicked out of the library for _.', 'The next big sport at the Olympics: _.', 'My superpower is _.', 'In the future, money will be replaced by _.',
  'Scientists were shocked to discover _ on Mars.', 'The worst birthday present ever: _.', 'My autobiography will be called "_".', 'Every good movie needs _.', 'What\'s that smell? _.', 'The teacher sent me home because of _.', 'Our team\'s secret weapon: _.', 'The museum\'s new exhibit is all about _.',
  'I can\'t sleep because of _.', 'The king banned _ from the castle.', 'My dog is afraid of _.', 'For dessert, the chef recommends _.', 'The aliens came to Earth for _.', 'I never leave the house without _.', 'The winner gets a lifetime supply of _.', 'The pirates found a chest full of _.',
  'My phone\'s battery died because of _.', 'The doctor prescribed _ three times a day.', 'What ended the friendship? _.', 'The new theme park ride is called "_".', 'The ghost in my house keeps leaving _.', 'In my wallet you\'ll find _.', 'The robot uprising was stopped by _.', 'The band\'s first hit was "_".',
  'My goals for this year: less stress, more _.', 'The magician pulled _ out of his hat.', 'The one thing that always makes me cry: _.', 'The plane had to land because of _.', 'Instead of a handshake, I prefer _.', 'The school play was ruined by _.', 'The best way to wake up: _.', 'I traded my sandwich for _.',
  'The internet broke because of _.', 'The dragon doesn\'t want gold. It wants _.', 'The time traveler brought back _.', 'My roommate\'s only rule: no _.', 'The weather tomorrow: cloudy with a chance of _.', 'I won the argument with _.', 'They don\'t teach you about _ in school.', 'The new emoji everyone needed: _.',
];

const kCardAnswers = [
  'a suspicious amount of cheese', 'my aim', 'a very confident pigeon', 'one single sock', 'blaming the ping', 'a dance nobody asked for', 'grandma\'s secret account', 'an emotional support potato', 'seventeen alarms', 'a trampoline in the kitchen', 'rushing B with a knife', 'free Wi-Fi', 'the wrong group chat', 'a llama in sunglasses',
  'expired yogurt', 'my tragic backstory', 'a motivational goose', 'an all-you-can-eat buffet', 'crying in the supermarket', 'the last slice of pizza', 'a haunted toaster', 'aggressive jazz hands', 'forgetting my own birthday', 'a shopping cart with a broken wheel', 'pretending to understand art', 'a duck with a business plan', 'the floor being lava', 'an ancient curse, but a polite one',
  'unskippable ads', 'a 40-minute voice message', 'my neighbour\'s drum solo', 'a raccoon with a knife collection', 'a hug that lasts too long', 'socks with sandals', 'the group project', 'a surprise quiz', 'three kids in a trench coat', 'an extremely small horse', 'glitter that never goes away', 'the silent treatment', 'a wizard on a scooter', 'cold fries',
  'karaoke at 3 in the morning', 'a microwave with feelings', 'the instructions, upside down', 'one more round, I promise', 'a statue of me', 'spoilers', 'a monkey in charge', 'pineapple on everything', 'an awkward wave', 'my collection of spoons', 'a really long nap', 'an apology cake', 'loud chewing', 'a turtle with a deadline',
  'winning by accident', 'the smell of victory, and onions', 'a bubble bath in full armour', 'an unpaid parking ticket', 'dramatic background music', 'my evil twin', 'a helicopter parent with a helicopter', 'nothing but ketchup', 'a secret handshake with 46 steps', 'the cat\'s lawyer', 'a tiny hat', 'moonwalking away', 'a password nobody remembers', 'a potato that looks like me',
  'the wrong Zoom background', 'a squirrel with trust issues', 'the last brain cell', 'a suspiciously quiet toddler', 'an umbrella indoors', 'free samples', 'a very slow chase', 'high fives from strangers', 'half a plan', 'the good scissors', 'a penguin in a hurry', 'the power of friendship, sadly', 'a broken chair and a dream', 'yelling "I\'m lagging"',
  'an invisible friend with opinions', 'the biggest sandwich in town', 'a map drawn by a toddler', 'one brave hamster', 'a lie about being on my way', 'my search history', 'an opera about parking', 'a grandpa on a skateboard', 'the world\'s worst disguise', 'all the glue', 'a bread-based economy', 'a mild inconvenience', 'the boss music', 'accidental poetry',
  'a parrot that tells secrets', 'a spreadsheet for feelings', 'running out of milk', 'a cape, for everyday use', 'sitting on the remote', 'an enormous rubber duck', 'an overdue library book', 'a fort made of pillows', 'five more minutes', 'a llama drama', 'the sequel nobody wanted', 'a round of applause for no reason', 'being chased by bees', 'the wrong kind of mushroom soup',
];

const kBigQuestions = [
  'If animals could talk, which one would be the rudest?', 'What would you do on the last day before summer never ends?', 'What is the worst thing to say on a first date?', 'You rule the world for a day. What is your first law?', 'What do fish talk about all day?', 'What is the best excuse for being late?', 'If your life had a warning label, what would it say?',
  'What should be taught in school but isn\'t?', 'What is really at the bottom of the ocean?', 'Your pet writes a book. What is its title?', 'What would make a horrible ice cream flavour?', 'What is the most useless superpower?', 'How did the dinosaurs really die?', 'What is your teammate doing instead of helping?', 'What would aliens put in a review of Earth?',
  'What is the secret to happiness?', 'What sound should cars make?', 'What is hiding under your bed?', 'What is the worst job in a castle?', 'What would you find in a wizard\'s fridge?', 'What do statues do at night?', 'Why did the chicken really cross the road?', 'What is the worst name for a restaurant?', 'What would you ask a ghost?',
  'What is the first thing you would do as a cat?', 'What is a good name for a bad band?', 'What is the best thing to shout before jumping into a pool?', 'What do you bring to a party on the Moon?', 'How would you explain the internet to a knight?', 'What is the opposite of a banana?',
];

const kSillyAnswers = [
  'Definitely the goose.', 'Free pizza for everyone, forever.', 'Probably taxes.', 'It was my brother, not me.', 'A nap. The answer is always a nap.', 'Ask my lawyer, he is a cat.', 'Three raccoons and a dream.', 'Whatever it is, I regret it.', 'Something with cheese.', 'More socks than you would think.',
  'The Wi-Fi went out and we all changed.', 'I would simply walk away, slowly.', 'Loud, wet, and a little bit purple.', 'That\'s classified.', 'Lasagna.', 'One very long queue.', 'I panicked and said "you too".', 'A tiny hat would fix it.', 'Nothing good comes after midnight.', 'Two ducks. Maybe three.',
];

const kDrawWords = [
  'house', 'tree', 'sun', 'cat', 'fish', 'car', 'boat', 'flower', 'star', 'moon', 'cloud', 'umbrella', 'pizza', 'ice cream', 'balloon', 'snowman', 'apple', 'banana', 'carrot', 'cake', 'ghost', 'crown', 'key', 'sword', 'bridge', 'mountain', 'volcano', 'rocket', 'robot', 'guitar', 'piano', 'drum', 'bicycle', 'train', 'airplane',
  'helicopter', 'ladder', 'chair', 'lamp', 'clock', 'glasses', 'hat', 'shoe', 'sock', 'shirt', 'backpack', 'pencil', 'book', 'computer', 'phone', 'camera', 'candle', 'fire', 'lightning', 'rain', 'rainbow', 'snail', 'spider', 'butterfly', 'bee', 'snake', 'elephant', 'giraffe', 'penguin', 'duck', 'owl', 'shark', 'whale', 'octopus',
  'crab', 'turtle', 'frog', 'mouse', 'rabbit', 'dog', 'horse', 'cow', 'pig', 'lion', 'dragon', 'unicorn', 'mermaid', 'pirate', 'king', 'wizard', 'angel', 'skeleton', 'castle', 'tent', 'island', 'beach', 'cactus', 'mushroom', 'leaf', 'acorn', 'bone', 'egg', 'cheese', 'burger', 'hot dog', 'donut', 'cookie', 'cup', 'spoon', 'fork',
  'knife', 'scissors', 'hammer', 'saw', 'anchor', 'treasure', 'map', 'magnet', 'bell', 'trophy', 'medal', 'ball', 'goal', 'kite', 'swing', 'slide', 'skateboard', 'snowflake', 'igloo', 'pyramid', 'windmill', 'lighthouse', 'telescope', 'planet', 'alien', 'heart', 'eye', 'hand', 'foot', 'nose', 'mouth', 'tooth', 'beard', 'bed', 'door', 'window',
];

/// What a bot draws: lines of "colour,width:x,y,x,y…" on 1000 by 1000.
const kBotDrawings = <String, List<String>>{
  'house': ['0,8:250,450,250,850,750,850,750,450', '1,8:200,470,500,200,800,470,200,470', '0,6:440,850,440,640,560,640,560,850', '3,6:300,540,300,640,390,640,390,540,300,540', '3,6:620,540,620,640,710,640,710,540,620,540', '0,6:640,320,640,230,700,230,700,370'],
  'tree': ['5,16:470,880,470,560', '5,16:530,880,530,560', '2,14:500,560,300,540,250,420,340,300,500,230,660,300,750,420,700,540,500,560', '2,10:360,450,440,400,520,460,600,400'],
  'sun': ['4,10:500,350,610,390,650,500,610,610,500,650,390,610,350,500,390,390,500,350', '4,8:500,280,500,170', '4,8:500,720,500,830', '4,8:280,500,170,500', '4,8:720,500,830,500', '4,8:340,340,260,260', '4,8:660,340,740,260', '4,8:340,660,260,740', '4,8:660,660,740,740'],
  'cat': ['0,8:330,420,330,250,430,340,570,340,670,250,670,420,680,560,600,680,500,710,400,680,320,560,330,420', '0,10:420,470,425,475', '0,10:580,470,585,475', '1,8:480,550,520,550,500,575,480,550', '0,5:350,560,220,530', '0,5:350,590,220,610', '0,5:650,560,780,530', '0,5:650,590,780,610', '0,6:500,575,460,620,430,610', '0,6:500,575,540,620,570,610'],
  'fish': ['3,8:220,500,360,370,540,360,680,500,540,640,360,630,220,500', '3,8:680,500,820,380,820,620,680,500', '0,12:340,470,345,472', '3,6:470,420,520,500,470,580'],
  'car': ['1,8:180,640,180,520,320,500,420,370,640,370,740,500,840,530,840,640,180,640', '0,10:300,600,240,650,300,710,360,650,300,600', '0,10:700,600,640,650,700,710,760,650,700,600', '3,6:430,490,460,410,530,410,530,490,430,490', '3,6:570,490,570,410,630,410,690,490,570,490'],
  'boat': ['5,8:200,620,800,620,700,780,300,780,200,620', '0,8:500,620,500,220', '0,8:520,240,720,560,520,560,520,240', '0,8:480,300,340,560,480,560', '3,6:120,840,220,810,320,840,420,810,520,840,620,810,720,840,860,810'],
  'flower': ['2,10:500,900,500,520', '2,8:500,760,620,680,500,720', '1,10:500,430,440,330,500,250,560,330,500,430', '1,10:500,430,620,380,690,430,620,480,500,430', '1,10:500,430,560,540,500,610,440,540,500,430', '1,10:500,430,380,380,310,430,380,480,500,430', '4,16:490,430,510,430'],
  'star': ['4,10:500,200,580,420,810,420,620,560,690,790,500,650,310,790,380,560,190,420,420,420,500,200'],
  'moon': ['4,10:600,220,420,280,340,450,370,640,500,770,660,780,520,680,470,520,490,350,600,220'],
  'cloud': ['3,10:280,620,200,560,240,460,350,450,390,350,520,320,620,400,740,400,800,500,740,610,280,620'],
  'umbrella': ['1,10:200,500,260,330,410,240,590,240,740,330,800,500,700,450,600,500,500,450,400,500,300,450,200,500', '0,10:500,240,500,780,470,830,420,820,410,780'],
  'pizza': ['5,10:500,850,220,300,500,220,780,300,500,850', '1,12:430,400,470,400,470,440,430,440,430,400', '1,12:560,450,600,450,600,490,560,490,560,450', '1,12:480,580,520,580,520,620,480,620,480,580'],
  'ice cream': ['5,8:380,520,500,880,620,520,380,520', '1,10:380,520,340,420,400,320,500,290,600,320,660,420,620,520'],
  'balloon': ['1,10:500,600,380,480,360,340,440,230,560,230,640,340,620,480,500,600', '0,5:500,600,480,700,520,790,490,890'],
  'snowman': ['3,8:500,900,370,840,360,710,500,640,640,710,630,840,500,900', '3,8:500,640,410,590,410,490,500,440,590,490,590,590,500,640', '3,8:500,440,440,400,440,320,500,280,560,320,560,400,500,440', '0,10:480,350,482,352', '0,10:520,350,522,352', '4,8:500,375,560,385', '5,6:410,540,280,470', '5,6:590,540,720,470'],
};
