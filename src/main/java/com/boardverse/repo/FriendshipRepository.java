package com.boardverse.repo;
import com.boardverse.domain.Friendship;
import com.boardverse.domain.User;
import org.springframework.data.jpa.repository.JpaRepository;
import java.util.List;
import java.util.Optional;
public interface FriendshipRepository extends JpaRepository<Friendship, Long> {
    Optional<Friendship> findByRequesterAndAddressee(User requester, User addressee);
    List<Friendship> findByRequesterOrAddressee(User a, User b);
}
