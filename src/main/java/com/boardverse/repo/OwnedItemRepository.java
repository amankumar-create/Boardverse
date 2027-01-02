package com.boardverse.repo;
import com.boardverse.domain.OwnedItem;
import com.boardverse.domain.User;
import org.springframework.data.jpa.repository.JpaRepository;
import java.util.List;
public interface OwnedItemRepository extends JpaRepository<OwnedItem, Long> {
    List<OwnedItem> findByUser(User user);
    boolean existsByUserAndItemId(User user, String itemId);
}
