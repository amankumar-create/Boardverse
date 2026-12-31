package com.boardverse.repo;
import com.boardverse.domain.Post;
import com.boardverse.domain.PostLike;
import com.boardverse.domain.User;
import org.springframework.data.jpa.repository.JpaRepository;
public interface PostLikeRepository extends JpaRepository<PostLike, Long> {
    long countByPost(Post post);
    boolean existsByPostAndUser(Post post, User user);
    void deleteByPostAndUser(Post post, User user);
}
