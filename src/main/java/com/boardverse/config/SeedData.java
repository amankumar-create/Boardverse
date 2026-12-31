package com.boardverse.config;

import com.boardverse.domain.User;
import com.boardverse.repo.PostRepository;
import com.boardverse.repo.UserRepository;
import com.boardverse.domain.Post;
import com.boardverse.service.AuthService;
import com.boardverse.service.SocialService;
import org.springframework.boot.CommandLineRunner;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;

/** Demo accounts + starter feed so the app isn't empty on first run. */
@Configuration
public class SeedData {

    @Bean
    CommandLineRunner seed(AuthService auth, SocialService social,
                           UserRepository users, PostRepository posts) {
        return args -> {
            if (users.count() > 0) return;
            User aman = auth.register("aman", "demo1234", "Aman");
            aman.setBio("Building BoardVerse 🎲 SDE-2, backend Java");
            aman.setAvatarColor("#B4FF39");
            aman.recordMatch(true, 320);
            aman.recordMatch(true, 0);
            aman.recordMatch(false, 0);
            users.save(aman);

            User priya = auth.register("priya", "demo1234", "Priya");
            priya.setBio("Ludo champion. Challenge me.");
            priya.setAvatarColor("#FF6B9D");
            priya.recordMatch(true, 450);
            priya.recordMatch(true, 0);
            users.save(priya);

            User rohan = auth.register("rohan", "demo1234", "Rohan");
            rohan.setBio("Connect Four tactician");
            rohan.setAvatarColor("#4DC9FF");
            rohan.recordMatch(true, 210);
            users.save(rohan);

            social.requestFriend(aman, "priya");
            social.requestFriend(priya, "aman"); // mutual -> accepted
            social.requestFriend(rohan, "aman"); // pending incoming for aman

            posts.save(new Post(priya,
                    "Just hit 450 points 👑 Who's brave enough for a Ludo match tonight?", null));
            posts.save(new Post(aman,
                    "BoardVerse is live! Ludo, Snakes & Ladders, Connect Four — and new games plug in with one class. 🎲", null));
            posts.save(new Post(rohan,
                    "🏆 Rohan won a game of Connect Four on BoardVerse! (+100 pts)", "match-result"));
        };
    }
}
