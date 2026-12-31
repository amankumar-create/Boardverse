package com.boardverse.domain;

import jakarta.persistence.*;

@Entity
@Table(name = "friendships", uniqueConstraints = @UniqueConstraint(columnNames = {"requester_id", "addressee_id"}))
public class Friendship {
    public enum Status { PENDING, ACCEPTED }

    @Id @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @ManyToOne(optional = false) private User requester;
    @ManyToOne(optional = false) private User addressee;

    @Enumerated(EnumType.STRING)
    private Status status = Status.PENDING;

    protected Friendship() {}

    public Friendship(User requester, User addressee) {
        this.requester = requester;
        this.addressee = addressee;
    }

    public Long getId() { return id; }
    public User getRequester() { return requester; }
    public User getAddressee() { return addressee; }
    public Status getStatus() { return status; }
    public void setStatus(Status status) { this.status = status; }
}
