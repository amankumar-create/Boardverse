package com.boardverse.repo;

import com.boardverse.domain.DirectMessage;
import com.boardverse.domain.User;
import org.springframework.data.domain.Pageable;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.time.Instant;
import java.util.List;

public interface DirectMessageRepository extends JpaRepository<DirectMessage, Long> {

    /** Newest-first page of the conversation between a and b (either direction). */
    @Query("select m from DirectMessage m where " +
            "(m.sender = :a and m.recipient = :b) or (m.sender = :b and m.recipient = :a) " +
            "order by m.createdAt desc, m.id desc")
    List<DirectMessage> conversation(User a, User b, Pageable pageable);

    /** Unread counts per sender for me: rows of [senderId, count]. */
    @Query("select m.sender.id, count(m) from DirectMessage m " +
            "where m.recipient = :me and m.readAt is null group by m.sender.id")
    List<Object[]> unreadCounts(User me);

    @Modifying
    @Query("update DirectMessage m set m.readAt = :now " +
            "where m.recipient = :me and m.sender = :other and m.readAt is null")
    int markRead(@Param("me") User me, @Param("other") User other,
                 @Param("now") Instant now);
}
