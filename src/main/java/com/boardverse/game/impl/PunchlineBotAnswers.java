package com.boardverse.game.impl;

import java.util.List;
import java.util.Map;

/**
 * Canned bot answers for Punchline — gross/dark-funny, non-graphic — keyed
 * by question category with a generic pool as fallback. Bots pick one not
 * already used this round so multi-bot rooms don't repeat themselves.
 */
final class PunchlineBotAnswers {

    private PunchlineBotAnswers() {}

    static final Map<String, List<String>> BY_CATEGORY = Map.of(
            PunchlineQuestions.GROSS, List.of(
                    "Sweating hot sauce. I cry at funerals and at tacos now.",
                    "My farts would be purple. Royalty, but make it nasty.",
                    "I'd lick the shopping trolley handle. I fear nothing anymore.",
                    "Earwax currency? I'm basically a billionaire with bad hygiene.",
                    "A second nose. One for show, one for the crimes.",
                    "Toe jam smoothie. I said what I said.",
                    "My burp foghorn has already sunk two friendships.",
                    "Socks worn for a month by a marathon runner. Character building.",
                    "Belly button lint: nature's pocket, full of regrets.",
                    "Hiccup levitation — I float, I panic, I float higher."),
            PunchlineQuestions.DARK, List.of(
                    "'We put the fun in funeral' — loyalty card, tenth one free.",
                    "Welcome aboard, the pilot is also nervous, that's normal, right?",
                    "My last words? 'Hold my drink and watch this.'",
                    "A parachute slogan: 'Mostly works, most of the time.'",
                    "The dentist sighing and saying 'interesting' is never good.",
                    "Name the ship 'Unsinkable II'. What could go wrong?",
                    "Fortune cookie: 'That wasn't chicken.'",
                    "A hospital motto: 'We treat you like family. Distant family.'",
                    "Wedding toast: 'To the bride — may she never find the receipts.'",
                    "Surgeon saying 'oops' before we've even started."),
            PunchlineQuestions.MORBID, List.of(
                    "My ghost haunts the Wi-Fi router. Petty and devastating.",
                    "Funeral song: the ice-cream truck jingle. Nobody cries, everyone confused.",
                    "My skeleton complains about posture. Rich, coming from bones.",
                    "Time capsule: my browser history. Let future humans judge.",
                    "Last meal: gas-station sushi. Go out as I lived — recklessly.",
                    "Zombies keeping the habit of checking phones that don't work.",
                    "Death's day off? I'm doing all the things with warning labels.",
                    "Morgue Wi-Fi: 'NoBodyHome'. The password is 'cold'.",
                    "A skeleton orders soup. It goes straight through. He knew.",
                    "Afterlife worst job: haunting a group chat nobody reads."),
            PunchlineQuestions.AWKWARD, List.of(
                    "Pretend I was waving at the concept of joy itself.",
                    "'You too' to the waiter, then I simply live there now.",
                    "Google history: 'how to look busy', 'is it Friday yet', 'jobs'.",
                    "I introduce my best friend as 'this legend' and pray.",
                    "Text to boss: 'u up?' sent at 9 AM on a Monday.",
                    "Spinach in teeth? I just point at my own teeth and nod sadly.",
                    "Glass door? I meant to inspect it. With my face.",
                    "First date ending: showing them my 400-photo cat album.",
                    "Raise request: I slide a note across the table like a ransom.",
                    "Stomach growl? I blame the chair. The chair accepts."),
            PunchlineQuestions.LIFE, List.of(
                    "Locked in a supermarket? I become the mayor of aisle four.",
                    "The penguin gets the couch. I don't make the rules.",
                    "Lottery in one shop: I choose the shop that sells shops.",
                    "Mayor for a day: naps are mandatory, meetings are illegal.",
                    "Free boat, no questions: the catch is definitely pirates.",
                    "Zombie apocalypse, last search: 'nearest snacks, no zombies'.",
                    "Last pizza slice justification: I did the dishes in my mind.",
                    "Haunted mansion house-sitting: I charge the ghosts rent.",
                    "Marathon in office clothes: I call it a networking event.",
                    "Goat negotiation: I offer snacks, it offers chaos. Deal."),
            PunchlineQuestions.ONELINER, List.of(
                    "Restaurant name: 'Probably Edible'. Five stars pending.",
                    "Invisible socks: 'You can't see them. That's the point.'",
                    "Mortician band: 'Depreciation Station'. Encore is a eulogy.",
                    "Perfume name: 'Regret, by Someone'.",
                    "Warning label for Mondays: 'Side effects include Tuesday.'",
                    "Superhero: Captain Mildly Damp. He makes things slightly wet.",
                    "Ghost dating app: 'Boo'd Up'.",
                    "Ice cream flavour: 'Lukewarm Soup Surprise'.",
                    "Wi-Fi name: 'FBI Surveillance Van 4'.",
                    "Gym name: 'No Pain, No... Actually Just Pain'."));

    static final List<String> GENERIC = List.of(
            "I asked my cat. She knocked the answer off the table.",
            "Bold of you to assume I have a plan for this.",
            "Step one: panic. Step two: snacks. Step three: profit?",
            "My therapist said not to answer questions like this anymore.",
            "I would simply not. Next question.",
            "This is above my pay grade and below my dignity.",
            "I blame society, and also Dave. Mostly Dave.",
            "Answer unclear, ask again after coffee.",
            "Whatever happens, I'm telling the group chat first.",
            "Legally, I cannot confirm or deny the funny answer.",
            "I choose chaos. It's the only consistent option.",
            "My ghost will explain it later. He's funnier than me.");
}
