package com.boardverse.game.impl;

import java.util.List;

/**
 * Punchline question pool: 132 prompts, all weird / nasty / gross / dark
 * (non-graphic). A room draws without replacement, so a question never
 * repeats within a session.
 */
final class PunchlineQuestions {

    record Question(String category, String text) {}

    static final String GROSS = "Gross hypotheticals";
    static final String DARK = "Dark humour";
    static final String MORBID = "Morbid & macabre";
    static final String AWKWARD = "Awkward & unhinged";
    static final String LIFE = "Unhinged life";
    static final String ONELINER = "Nasty one-liners";

    private PunchlineQuestions() {}

    static final List<Question> ALL = List.of(
            // ---- Gross hypotheticals ----
            q(GROSS, "What would be the grossest superpower to have?"),
            q(GROSS, "If you had to eat one thing from a public toilet seat, what and why?"),
            q(GROSS, "What if humans shed their skin like snakes, but only in public?"),
            q(GROSS, "Your sweat now smells like whatever you last ate. What's your strategy?"),
            q(GROSS, "What if every burp you did sounded like a foghorn?"),
            q(GROSS, "Which body part would you least want to grow a second copy of?"),
            q(GROSS, "What if your tears were replaced with hot sauce?"),
            q(GROSS, "You must wear socks someone else wore for a month. Whose and why?"),
            q(GROSS, "What if farts were visible as coloured clouds? What colour are yours?"),
            q(GROSS, "What's the worst thing to find floating in your soup?"),
            q(GROSS, "If your nose ran constantly for a year, how would you cope?"),
            q(GROSS, "What if belly buttons collected everything you dropped?"),
            q(GROSS, "You have to lick one public surface. Choose your poison."),
            q(GROSS, "What if toenails grew as fast as hair?"),
            q(GROSS, "What's the grossest thing a toddler has probably done to you?"),
            q(GROSS, "If earwax was currency, how rich would you be?"),
            q(GROSS, "What if your breath could wilt plants but only on dates?"),
            q(GROSS, "You must drink a mystery smoothie. What's the worst ingredient combo?"),
            q(GROSS, "What if hiccups made you levitate a little each time?"),
            q(GROSS, "What's the nastiest smell you could weaponise?"),
            q(GROSS, "If you sweated glitter instead of sweat, what's the downside?"),
            q(GROSS, "What if every sneeze launched whatever was in your nose across the room?"),

            // ---- Dark humour ----
            q(DARK, "What's the worst thing to say during a job interview?"),
            q(DARK, "What's a terrible name for a funeral home's loyalty program?"),
            q(DARK, "What should never be written on a birthday cake?"),
            q(DARK, "What's the worst possible slogan for a parachute company?"),
            q(DARK, "What's a bad thing to hear from your pilot mid-flight?"),
            q(DARK, "What's the worst gift to bring to a housewarming?"),
            q(DARK, "What would be a terrible name for a life insurance company?"),
            q(DARK, "What's the last thing you want your dentist to say?"),
            q(DARK, "What's a terrible motto for a hospital?"),
            q(DARK, "What's the worst thing to whisper during a wedding ceremony?"),
            q(DARK, "What would be the worst name for a cruise ship?"),
            q(DARK, "What's a bad review to leave for a haunted house?"),
            q(DARK, "What's the worst possible fortune-cookie message?"),
            q(DARK, "What's a terrible thing to say to someone who just got a haircut?"),
            q(DARK, "What's the worst name for a retirement home band?"),
            q(DARK, "What should a surgeon never say right before surgery?"),
            q(DARK, "What's the worst possible name for a rollercoaster?"),
            q(DARK, "What's a bad thing to find written on your tombstone?"),
            q(DARK, "What's the worst slogan for a fire extinguisher brand?"),
            q(DARK, "What's a terrible toast to give at a wedding?"),
            q(DARK, "What's the worst thing to say when the elevator stops between floors?"),
            q(DARK, "What's a terrible name for a babysitting service?"),

            // ---- Morbid & macabre ----
            q(MORBID, "What would your ghost haunt first, and how petty would it be?"),
            q(MORBID, "What's the worst song to play at your own funeral?"),
            q(MORBID, "If your skeleton could talk, what would it complain about?"),
            q(MORBID, "What's a terrible thing to put in a time capsule for future humans?"),
            q(MORBID, "You get one last meal. What's the most cursed choice?"),
            q(MORBID, "What would aliens do with a human that would confuse them most?"),
            q(MORBID, "What's the worst way for a vampire to find out they're lactose intolerant?"),
            q(MORBID, "If zombies kept one human habit, which would be funniest?"),
            q(MORBID, "What's a bad epitaph for a mime?"),
            q(MORBID, "Your haunted house has one rule for ghosts. What is it?"),
            q(MORBID, "What's the worst thing to find in a coffin you just bought?"),
            q(MORBID, "If Death took a day off, what's the first thing you'd do?"),
            q(MORBID, "What's a terrible name for a morgue's Wi-Fi network?"),
            q(MORBID, "What would a skeleton order at a restaurant?"),
            q(MORBID, "What's the worst possible last words?"),
            q(MORBID, "If your shadow died before you, how would you know?"),
            q(MORBID, "What's a bad thing to say to a ghost who's clearly upset?"),
            q(MORBID, "You inherit a cursed object. What's the curse?"),
            q(MORBID, "What's the worst job in the afterlife?"),
            q(MORBID, "If reincarnation is real, what's your most embarrassing next life?"),
            q(MORBID, "What's a terrible slogan for a crematorium?"),
            q(MORBID, "What would you haunt if you could only haunt one appliance?"),

            // ---- Awkward & unhinged ----
            q(AWKWARD, "What's something you should never Google at work?"),
            q(AWKWARD, "What's the worst text to accidentally send to your boss?"),
            q(AWKWARD, "You liked your ex's photo from 2019 at 3 AM. What's the cover story?"),
            q(AWKWARD, "What's the worst thing to say when someone shows you their baby photo?"),
            q(AWKWARD, "You're stuck in a lift with your ex and their new partner. Opening line?"),
            q(AWKWARD, "What's a terrible excuse for being late to your own wedding?"),
            q(AWKWARD, "You called your teacher 'mom'. How do you play it off?"),
            q(AWKWARD, "What's the worst way to end a first date?"),
            q(AWKWARD, "Your stomach growls loudly in a quiet exam hall. Your excuse?"),
            q(AWKWARD, "What's a bad compliment to give your in-laws' cooking?"),
            q(AWKWARD, "You sneezed directly into someone's face on a date. Recovery line?"),
            q(AWKWARD, "What's the worst small talk topic at a family dinner?"),
            q(AWKWARD, "You walked into a glass door in front of a crowd. What's the move?"),
            q(AWKWARD, "What's the worst thing to say during a moment of silence?"),
            q(AWKWARD, "What's a terrible way to break up with someone over text?"),
            q(AWKWARD, "You forgot your best friend's name mid-introduction. What do you say?"),
            q(AWKWARD, "What's the worst way to ask for a raise?"),
            q(AWKWARD, "You waved at someone who wasn't waving at you. Recovery move?"),
            q(AWKWARD, "What's a bad way to tell someone they have spinach in their teeth?"),
            q(AWKWARD, "You laughed at a joke nobody else found funny. How do you recover?"),
            q(AWKWARD, "What's the worst thing to say to a stranger whose fly is down?"),
            q(AWKWARD, "You sent 'you too' when the waiter said enjoy your meal. Now what?"),

            // ---- Unhinged life ----
            q(LIFE, "You get locked in a supermarket overnight. What's for dinner?"),
            q(LIFE, "A penguin shows up at your door with a suitcase. What do you do?"),
            q(LIFE, "You find a briefcase of money with a note saying 'don't'. Now what?"),
            q(LIFE, "You're mayor for one day. What's your first ridiculous law?"),
            q(LIFE, "You wake up famous for something embarrassing. What was it?"),
            q(LIFE, "A stranger offers you a free boat, no questions asked. What's the catch?"),
            q(LIFE, "Your phone dies at 1% during a zombie apocalypse. Last search?"),
            q(LIFE, "You accidentally join a marathon in office clothes. Strategy?"),
            q(LIFE, "The last slice of pizza is yours if you can justify it. Go."),
            q(LIFE, "Your boss asks you to house-sit a haunted mansion. Conditions?"),
            q(LIFE, "You find your childhood diary. What's the most embarrassing entry?"),
            q(LIFE, "A time traveller warns you about next Tuesday. What do you prepare?"),
            q(LIFE, "You must swap jobs with a stranger for a week. Which job do you dread?"),
            q(LIFE, "Your neighbour's goat keeps escaping into your garden. Negotiation strategy?"),
            q(LIFE, "You win the lottery but must spend it all in one shop. Which shop?"),
            q(LIFE, "The power's out for a week and the fridge is full of fish. Plan?"),
            q(LIFE, "You inherit a lighthouse and a foghorn that won't stop. First move?"),
            q(LIFE, "You can only eat one food for a year. What's the loophole?"),
            q(LIFE, "Your car breaks down in the desert with a clown. Who drives?"),
            q(LIFE, "You must live in a treehouse with 40 pigeons for a month. Biggest problem?"),
            q(LIFE, "Free trip anywhere, but your travel buddy is a haunted doll. Where?"),
            q(LIFE, "Your flight is delayed 12 hours with only a vending machine. Survival plan?"),

            // ---- Nasty one-liners ----
            q(ONELINER, "What's the worst possible name for a restaurant?"),
            q(ONELINER, "Invent a slogan for a company that sells invisible socks."),
            q(ONELINER, "What's a terrible name for a perfume?"),
            q(ONELINER, "Write a warning label for Mondays."),
            q(ONELINER, "Name a superhero whose power is mildly inconvenient."),
            q(ONELINER, "What's a bad name for a dating app for ghosts?"),
            q(ONELINER, "Invent a flavour of ice cream nobody asked for."),
            q(ONELINER, "What's the worst name for a Wi-Fi network?"),
            q(ONELINER, "Name a movie sequel that should never exist."),
            q(ONELINER, "What's a terrible name for a gym?"),
            q(ONELINER, "Invent a holiday celebrating something gross. How do we celebrate?"),
            q(ONELINER, "What's a bad slogan for a dentist who hates teeth?"),
            q(ONELINER, "Name a cocktail that sounds like a mistake."),
            q(ONELINER, "Write the opening line of the world's worst novel."),
            q(ONELINER, "What's a terrible name for a pet snake?"),
            q(ONELINER, "Invent a board game that ends friendships and marriages."),
            q(ONELINER, "What's a bad name for a luxury hotel with a haunted basement?"),
            q(ONELINER, "Write a fortune for someone who just stepped on Lego."),
            q(ONELINER, "Name a rap album by a funeral director."),
            q(ONELINER, "What's the worst name for a coffee shop?"),
            q(ONELINER, "Name a band made entirely of morticians."),
            q(ONELINER, "Write a haiku about stepping on something wet in socks."));

    private static Question q(String category, String text) {
        return new Question(category, text);
    }
}
