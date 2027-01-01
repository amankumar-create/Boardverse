package com.boardverse;

import com.boardverse.domain.User;
import com.boardverse.service.AuthService;
import com.fasterxml.jackson.databind.ObjectMapper;
import org.junit.jupiter.api.Test;

import java.lang.reflect.Field;
import java.time.Instant;
import java.util.Base64;
import java.util.Map;

import static org.junit.jupiter.api.Assertions.assertTrue;

class AuthServiceTest {

    @Test
    void issuedTokenLastsAboutThirtyDays() throws Exception {
        AuthService auth = new AuthService(null, "test-secret");
        User u = new User("aman", "hash", "aman69");
        Field f = User.class.getDeclaredField("id");
        f.setAccessible(true);
        f.set(u, 1L);
        String token = auth.issueToken(u);
        @SuppressWarnings("unchecked")
        Map<String, Object> payload = new ObjectMapper().readValue(
                Base64.getUrlDecoder().decode(token.split("\\.")[1]), Map.class);
        long ttl = ((Number) payload.get("exp")).longValue()
                - Instant.now().getEpochSecond();
        long thirtyDays = 30L * 24 * 3600;
        assertTrue(ttl > thirtyDays - 60 && ttl <= thirtyDays,
                "ttl was " + ttl);
    }
}
