package com.boardverse.domain;

import jakarta.persistence.*;
import java.time.Instant;

@Entity
@Table(name = "posts")
public class Post {
    @Id @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @ManyToOne(optional = false) private User author;

    @Column(nullable = false, length = 1000)
    private String text;

    /** e.g. "match-result" for auto-posts, null for normal posts */
    @Column(length = 40)
    private String kind;

    private Instant createdAt = Instant.now();

    protected Post() {}

    public Post(User author, String text, String kind) {
        this.author = author;
        this.text = text;
        this.kind = kind;
    }

    public Long getId() { return id; }
    public User getAuthor() { return author; }
    public String getText() { return text; }
    public String getKind() { return kind; }
    public Instant getCreatedAt() { return createdAt; }
}
