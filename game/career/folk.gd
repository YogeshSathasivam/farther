class_name Folk
extends RefCounted
## The people one works for: somebody at every firm, shop and café, each with a way of talking, and passengers who come
## back. They remember who drove for them, and how. All of them are invented.

const FIRST := ["Ingrid", "Matteo", "Bea", "Yusuf", "Olga", "Dario", "Wanda", "Curtis", "Leonie", "Arvid", "Salma", "Piet", "Gwen", "Ravi", "Marta", "Enzo", "Hilde", "Femi", "Doris", "Stellan"]

## What somebody says: with the job, to a driver known already, to an old hand, and after a good, a fair and a poor drive.
const VOICES := {
	"dry": {
		"ask": ["It needs to be somewhere else. That is where you come in.", "Nothing special. Just bring it there in one piece.", "I would do it myself, but I have met my driving.", "The address is right. I checked it twice. Once would have done."],
		"again": ["You again. Good. You know how it goes.", "I had hoped it would be you. Do not let it go to your head."],
		"fond": ["I told them nobody else is to touch it.", "I have stopped worrying when you drive. It leaves me with nothing to do."],
		"good": ["No complaints. That is high praise from me.", "On paper it looks perfect. In the yard too."],
		"fair": ["It arrived. We will leave it at that.", "Fine. Mostly."],
		"poor": ["It looks as if it had walked here.", "We will say it was the weather."]},
	"warm": {
		"ask": ["Thank you for helping us out. Take your time.", "So good that you are free. Have a safe drive.", "They are waiting for this. You will make somebody's day.", "Drive carefully, and never mind the clock too much."],
		"again": ["How nice, it's you! That makes my day easier.", "Hello again! I kept this one for you."],
		"fond": ["There is always coffee here for you, you know that.", "My family asks after you by now."],
		"good": ["Wonderful. They were so happy with it.", "You are a treasure. Thank you."],
		"fair": ["Thank you, dear. It all worked out.", "Thanks for the trouble. See you soon."],
		"poor": ["Never mind. We all have days like that.", "Oh dear. Well, nobody was hurt."]},
	"brisk": {
		"ask": ["Quick one for you. Address is on the paper.", "Load, drive, done. All clear?", "Everything is ready. You only have to drive.", "No questions? Good. Go."],
		"again": ["You know the drill. Off you go.", "Good, somebody who doesn't need explaining."],
		"fond": ["For you I don't even check the papers.", "My best driver. Don't tell the others."],
		"good": ["Spot on. Next!", "That is how it's done."],
		"fair": ["All right. Done is done.", "That'll do."],
		"poor": ["We need to do better than that.", "Bumpy, was it? I can tell."]},
	"cheery": {
		"ask": ["Beautiful day for a drive, isn't it? Every day is!", "You drive, I'll cross my fingers. Teamwork!", "This one's been looking forward to the trip all morning!", "Off on an adventure! Well, a delivery. Same thing!"],
		"again": ["Hey, look who's here! My lucky star!", "It's you! The coffee machine and I are both delighted."],
		"fond": ["We should put your picture on the wall. I've picked the nail.", "I'd name a lorry after you, if they let me."],
		"good": ["Ha! Not a scratch! You're a magician.", "They rang to say thanks. They never ring!"],
		"fair": ["It got there! We count that as a win.", "Good enough for a biscuit."],
		"poor": ["Well, it has character now.", "Let's call that one a rehearsal."]},
}

## Passengers who come back. They live near where a career begins, each at the same address, and go to the same place.
## Every ride they tell the next part of their story. to: the kind of trip they take.
const REGULARS := [
	{"who": "Greta Holm", "to": "airfield", "hours": [[9.0, 18.0]], "story": ["To the airfield, please. No, no luggage. I only go to look.", "I used to fly, you know. Post, mostly. Letters weigh nothing, and all of them matter.", "They are mending an old one out there. A yellow one. I have opinions about how.", "They let me hold a spanner last time. Best day since spring.", "The yellow one's engine ran yesterday! For eleven seconds. I counted.", "It flew. And guess who was in the back seat. Drive on, I'll tell you all of it."]},
	{"who": "Sam Pickett", "to": "town", "hours": [[4.0, 9.0]], "story": ["Morning. Or night. I'm never sure. I bake bread.", "If you smell cinnamon, that's me. It doesn't come off.", "I'm trying out a new loaf. My cat refused it. The neighbours were kinder.", "Sold out by eight yesterday! Eight!", "They asked me to bake for the big fair. Three hundred loaves. I said yes before I could think.", "All three hundred gone, and there's one in this bag for you."]},
	{"who": "Dr Amara Osei", "to": "clinic", "hours": [[5.0, 9.0], [18.0, 24.0]], "wish": "quiet", "story": ["The hospital, please. I'm on duty. I'll just close my eyes for a moment.", "You brake very softly. People don't notice that. I do.", "Twins last night. Everybody is well. I'm smiling, I'm just too tired to show it.", "One of my patients sent me a drawing. I'm a giraffe in it. A good giraffe.", "They've offered me the day shift. I'd miss these roads at night.", "I took it. So this is the last ride in the dark. Thank you for every quiet one."]},
	{"who": "Mr Pell", "to": "station", "hours": [[8.0, 19.0]], "story": ["To the station. I'm collecting a clock. It's late, which is funny, if you think about it.", "I have forty-one clocks. My wife says forty-one is enough. It's a number, not a rule.", "Do you hear that ticking? That's not the car.", "They all struck twelve together yesterday. First time in nine years!", "The station's own clock has stopped. They asked me. Me!", "Look up when we get there. That's my work, up on the wall. Exactly on time."]},
	{"who": "Nora Quist", "to": "town", "hours": [[12.0, 22.0]], "wish": "gentle", "story": ["Mind the cello, please. It's older than all of us.", "I practise in the back room of a café. They say the cake sells better.", "I have to play for some very serious people soon. Do I look nervous? I'm nervous.", "I dropped my bow, and they laughed, and then I played the best I ever have.", "They wrote. I haven't opened it. Could you just … drive a little, first?", "Yes! They said yes! First concert in autumn, and you've a seat in the front row."]},
	{"who": "Tomasz Wilk", "to": "town", "hours": [[6.0, 20.0]], "story": ["I build walls. Today I'm buying an onion. It's a long story.", "I'm learning to cook. My soup and my mortar look much alike so far.", "My daughter ate it and asked for more. She's five. She also eats sand.", "Somebody told me about salt. Why did nobody tell me about salt before?", "Eight guests on Saturday. I drew a plan, like for a house.", "They stayed until two. Nobody wanted to go. That is what a house is for, no?"]},
	{"who": "Ines Moreau", "to": "sights", "hours": [[9.0, 17.0]], "story": ["I paint, but only what I have seen myself. Show me something, will you?", "That light on the hill last time! I've used up all my yellow.", "I painted the road. There's a tiny car on it. You may guess whose.", "Somebody wants to buy the one with the little car. I said no. Then I said maybe.", "They're hanging nine of them in the town hall. Nine!", "The one with the car isn't for sale. It's in the boot. It's yours."]},
	{"who": "Captain Brandt", "to": "station", "hours": [[7.0, 21.0]], "story": ["Did I ever tell you how I lost my hat at sea? No? Well. There was a storm.", "So, my hat. There was no wind at all that day. A gull took it.", "The hat! A bet, it was. I lost it at cards, fair and square.", "You keep asking about the hat. Very well: I left it on a train.", "They have a lost property office at this station, you know. I ask every week. For the look of it.", "They found it. Thirty years! Look at it. Doesn't it suit me?"]},
]


## Who speaks for a place: {key, who, voice}. key stands for the firm, wherever its yard is.
static func contact(place: Dictionary) -> Dictionary:
	var name := String(place.get("name", ""))
	var kind := String(place.get("kind", ""))
	if name == "" or not kind in ["depot", "cafe", "services", "station", "hospital", "bus_depot", "shop"]:
		return {}
	# A haulier has one person who plans the loads for all its yards. Everybody else belongs to one place.
	var key := name.get_slice(" ", 0) if kind == "depot" else WorldLink.full_name(place)
	var n := absi(hash("folk " + key))
	return {"key": key, "firm": name, "who": FIRST[n % FIRST.size()], "voice": VOICES.keys()[(n / 32) % VOICES.size()]}


## What a contact says. when: as in VOICES. n: how often they have said something, so that it is not always the same.
static func says(c: Dictionary, when: String, n: int) -> String:
	if c.is_empty():
		return ""
	var list: Array = VOICES[c["voice"]][when]
	return "%s: “%s”" % [c["who"], list[absi(n) % list.size()]]


## The words that come with a job, for somebody who drove for them so many times.
static func greeting(c: Dictionary, times: int, n: int = 0) -> String:
	return says(c, "ask" if times < 2 else ("again" if times < 7 else "fond"), times + n)


static func thanks(c: Dictionary, stars: float, times: int) -> String:
	return says(c, "good" if stars >= 4.4 else ("fair" if stars >= 3.2 else "poor"), times)


static func regular(who: String) -> Dictionary:
	for r: Dictionary in REGULARS:
		if r["who"] == who:
			return r
	return {}


## The part of the story that a passenger tells on their ride number so and so, from 0. After the last part they are
## simply glad to see you.
static func story(who: String, ride: int) -> String:
	var r := regular(who)
	if r.is_empty():
		return ""
	var parts: Array = r["story"]
	if ride < parts.size():
		return parts[ride]
	return ["Same as always, please. It's good to see you.", "You know the way. I'll just enjoy it.", "I told a friend about you. They're jealous."][ride % 3]
