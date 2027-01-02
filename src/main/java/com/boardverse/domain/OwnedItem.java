package com.boardverse.domain;

import jakarta.persistence.*;
import java.time.Instant;

/**
 * A premium wardrobe item a user has bought with coins. The unique
 * (user, item) constraint is the last line of double-buy protection:
 * a racing second purchase fails to insert and its transaction (with
 * the coin deduction) rolls back.
 */
@Entity
@Table(name = "owned_items",
        uniqueConstraints = @UniqueConstraint(columnNames = {"user_id", "item_id"}))
public class OwnedItem {
    @Id @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @ManyToOne(optional = false) private User user;

    @Column(name = "item_id", nullable = false, length = 60)
    private String itemId;

    private Instant createdAt = Instant.now();

    protected OwnedItem() {}

    public OwnedItem(User user, String itemId) {
        this.user = user;
        this.itemId = itemId;
    }

    public Long getId() { return id; }
    public User getUser() { return user; }
    public String getItemId() { return itemId; }
    public Instant getCreatedAt() { return createdAt; }
}
