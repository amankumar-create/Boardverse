package com.boardverse.domain;

import jakarta.persistence.*;
import java.time.Instant;

/** One persisted 1:1 message between friends. readAt null = unread. */
@Entity
@Table(name = "direct_messages", indexes = {
        @Index(name = "idx_dm_pair", columnList = "sender_id,recipient_id,created_at"),
        @Index(name = "idx_dm_unread", columnList = "recipient_id,read_at")
})
public class DirectMessage {
    @Id @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @ManyToOne(optional = false) private User sender;
    @ManyToOne(optional = false) private User recipient;

    @Column(nullable = false, length = 500)
    private String text;

    @Column(nullable = false)
    private Instant createdAt = Instant.now();

    private Instant readAt;

    protected DirectMessage() {}

    public DirectMessage(User sender, User recipient, String text) {
        this.sender = sender;
        this.recipient = recipient;
        this.text = text;
    }

    public Long getId() { return id; }
    public User getSender() { return sender; }
    public User getRecipient() { return recipient; }
    public String getText() { return text; }
    public Instant getCreatedAt() { return createdAt; }
    public Instant getReadAt() { return readAt; }
    public void setReadAt(Instant readAt) { this.readAt = readAt; }
}
