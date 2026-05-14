-- KHỞI TẠO CƠ SỞ DỮ LIỆU
CREATE DATABASE social_network;
USE social_network;

-- PHẦN 3 & 5: ĐẶC TẢ DỮ LIỆU & YÊU CẦU PHI CHỨC NĂNG (CASCADE DELETE)

-- 1. Bảng Users
CREATE TABLE Users (
    user_id INT AUTO_INCREMENT PRIMARY KEY,
    username VARCHAR(50) UNIQUE NOT NULL,
    password VARCHAR(255) NOT NULL,
    email VARCHAR(100) UNIQUE NOT NULL,
    created_at DATETIME DEFAULT CURRENT_TIMESTAMP
);

-- 2. Bảng Posts
CREATE TABLE Posts (
    post_id INT AUTO_INCREMENT PRIMARY KEY,
    user_id INT,
    content TEXT NOT NULL,
    created_at DATETIME DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (user_id) REFERENCES Users(user_id) ON DELETE CASCADE
);

-- REQ-06: Tối ưu hóa Newsfeed (Đánh chỉ mục cho thời gian tạo bài viết)
CREATE INDEX idx_post_created_at ON Posts(created_at);

-- 3. Bảng Comments
CREATE TABLE Comments (
    comment_id INT AUTO_INCREMENT PRIMARY KEY,
    post_id INT,
    user_id INT,
    content TEXT NOT NULL,
    created_at DATETIME DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (post_id) REFERENCES Posts(post_id) ON DELETE CASCADE,
    FOREIGN KEY (user_id) REFERENCES Users(user_id) ON DELETE CASCADE
);

-- 4. Bảng Friends
CREATE TABLE Friends (
    user_id INT,
    friend_id INT,
    status VARCHAR(20) CHECK (status IN ('pending', 'accepted')),
    PRIMARY KEY (user_id, friend_id),
    FOREIGN KEY (user_id) REFERENCES Users(user_id) ON DELETE CASCADE,
    FOREIGN KEY (friend_id) REFERENCES Users(user_id) ON DELETE CASCADE,
    CHECK (user_id != friend_id) -- Chặn tự kết bạn
);

-- 5. Bảng Likes
CREATE TABLE Likes (
    user_id INT,
    post_id INT,
    PRIMARY KEY (user_id, post_id),
    FOREIGN KEY (user_id) REFERENCES Users(user_id) ON DELETE CASCADE,
    FOREIGN KEY (post_id) REFERENCES Posts(post_id) ON DELETE CASCADE
);


-- PHẦN 4.1: TRUY VẤN & PHÂN QUYỀN (VIEWS)

-- REQ-01: Hiển thị hồ sơ người dùng an toàn (vw_UserInfo)

-- Giải pháp 1 (Nguyên mẫu đề bài - ACTIVE): Trích xuất cột cơ bản, ẩn mật khẩu.
-- Giải thích: Đáp ứng đúng 100% yêu cầu nghiệp vụ, đơn giản, dễ bảo trì.
CREATE OR REPLACE VIEW vw_UserInfo AS
SELECT user_id, username, email, created_at
FROM Users;

/*
-- Giải pháp 2 (Đề xuất tối ưu hóa Frontend - COMMENTED): Format sẵn ngày tháng.
-- Giải thích: Thay vì để Frontend phải xử lý múi giờ và format chuỗi ngày tháng, 
-- ta format sẵn định dạng thân thiện (VD: 'DD/MM/YYYY') ngay từ Database để giảm tải cho Client.
CREATE OR REPLACE VIEW vw_UserInfo AS
SELECT 
    user_id, 
    username, 
    email, 
    DATE_FORMAT(created_at, '%d/%m/%Y %H:%i') AS formatted_join_date
FROM Users;
*/

-- REQ-02: Báo cáo tương tác bài viết (vw_PostStatistics)

-- Giải pháp 1 (Nguyên mẫu đề bài - ACTIVE): Dùng LEFT JOIN và GROUP BY.
-- Giải thích: Cách viết phổ thông, gom nhóm (GROUP BY) tất cả các bảng để đếm.
CREATE OR REPLACE VIEW vw_PostStatistics AS
SELECT 
    p.post_id,
    p.content,
    u.username AS author_name,
    COUNT(DISTINCT l.user_id) AS total_likes,
    COUNT(DISTINCT c.comment_id) AS total_comments
FROM Posts p
JOIN Users u ON p.user_id = u.user_id
LEFT JOIN Likes l ON p.post_id = l.post_id
LEFT JOIN Comments c ON p.post_id = c.post_id
GROUP BY p.post_id, p.content, u.username;

/*
-- Giải pháp 2 (Tối ưu hóa Hiệu năng - COMMENTED): Dùng Correlated Subqueries (Truy vấn con).
-- Giải thích: Khi dữ liệu Likes và Comments lên tới hàng triệu dòng, việc JOIN 3-4 bảng khổng lồ 
-- rồi mới GROUP BY sẽ gây tràn bộ nhớ (Cartesian Explosion). Dùng Subquery đếm riêng biệt cho từng 
-- bài viết sẽ tận dụng Index tốt hơn và chạy nhanh hơn rất nhiều.
CREATE OR REPLACE VIEW vw_PostStatistics AS
SELECT 
    p.post_id,
    p.content,
    u.username AS author_name,
    (SELECT COUNT(*) FROM Likes l WHERE l.post_id = p.post_id) AS total_likes,
    (SELECT COUNT(*) FROM Comments c WHERE c.post_id = p.post_id) AS total_comments
FROM Posts p
JOIN Users u ON p.user_id = u.user_id;
*/

-- PHẦN 4.2: XỬ LÝ NGHIỆP VỤ (STORED PROCEDURES)

DELIMITER //


-- REQ-03: Đăng ký người dùng mới (sp_RegisterUser)

-- Giải pháp 1 (Nguyên mẫu đề bài - ACTIVE): SELECT kiểm tra trước, báo lỗi sau.
-- Giải thích: Quen thuộc với tư duy lập trình, đọc mã dễ hiểu: "Nếu có thì cản, nếu không thì thêm".
CREATE PROCEDURE sp_RegisterUser(
    IN p_username VARCHAR(50),
    IN p_password VARCHAR(255),
    IN p_email VARCHAR(100)
)
BEGIN
    IF EXISTS (SELECT 1 FROM Users WHERE email = p_email) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Email đã được sử dụng';
    ELSE
        INSERT INTO Users (username, password, email) 
        VALUES (p_username, p_password, p_email);
    END IF;
END //

/*
-- Giải pháp 2 (Tối ưu hóa Tốc độ & Race Condition - COMMENTED): Bắt lỗi Exception trực tiếp.
-- Giải thích: Thay vì tốn 1 nhịp đọc (SELECT) rồi mới ghi (INSERT) -> có nguy cơ lỗi đụng độ 
-- nếu 2 user đăng ký cùng lúc 1 mili-giây. Ta tiến hành INSERT luôn, nếu Database báo lỗi 
-- trùng lặp (Mã 1062 của UNIQUE constraint), ta bắt lỗi (DECLARE HANDLER) và trả về thông báo.
CREATE PROCEDURE sp_RegisterUser(
    IN p_username VARCHAR(50),
    IN p_password VARCHAR(255),
    IN p_email VARCHAR(100)
)
BEGIN
    DECLARE EXIT HANDLER FOR 1062
    BEGIN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Email đã được sử dụng';
    END;
    
    INSERT INTO Users (username, password, email) 
    VALUES (p_username, p_password, p_email);
END //
*/


-- REQ-04: Đăng bài viết mới (sp_CreatePost)

-- Giải pháp 1 (Nguyên mẫu đề bài - ACTIVE): Trả về tham số OUT post_id.
-- Giải thích: Tiết kiệm băng thông mạng, chỉ trả về 1 con số ID cho Backend.
CREATE PROCEDURE sp_CreatePost(
    IN p_user_id INT,
    IN p_content TEXT,
    OUT p_post_id INT
)
BEGIN
    INSERT INTO Posts (user_id, content) VALUES (p_user_id, p_content);
    SET p_post_id = LAST_INSERT_ID();
END //

/*
-- Giải pháp 2 (Tối ưu hóa cho Single Page Application (SPA) - COMMENTED): Trả về toàn bộ Record mới.
-- Giải thích: Thực tế khi Frontend đăng bài xong, họ cần ngày giờ tạo (created_at) và thông tin
-- để hiển thị ngay bài viết đó lên màn hình mà không cần gọi thêm 1 API GET nữa. Do đó trả về 1 dòng SELECT sẽ hữu dụng hơn.
CREATE PROCEDURE sp_CreatePost(
    IN p_user_id INT,
    IN p_content TEXT
)
BEGIN
    DECLARE v_new_id INT;
    INSERT INTO Posts (user_id, content) VALUES (p_user_id, p_content);
    SET v_new_id = LAST_INSERT_ID();
    
    -- Trả về nguyên 1 Row dữ liệu cho Backend
    SELECT * FROM Posts WHERE post_id = v_new_id;
END //
*/

-- REQ-05: Lấy danh sách bạn bè phân trang (sp_GetFriendsPaged)

-- Giải pháp 1 (Nguyên mẫu đề bài - ACTIVE): Dùng LIMIT / OFFSET truyền thống.
-- Giải thích: Dễ code, dễ truyền tham số Page_Number * Limit.
CREATE PROCEDURE sp_GetFriendsPaged(
    IN p_user_id INT,
    IN p_limit INT,
    IN p_offset INT
)
BEGIN
    SELECT u.username, u.email
    FROM Friends f
    JOIN Users u ON u.user_id = IF(f.user_id = p_user_id, f.friend_id, f.user_id)
    WHERE (f.user_id = p_user_id OR f.friend_id = p_user_id)
      AND f.status = 'accepted'
    LIMIT p_limit OFFSET p_offset;
END //

/*
-- Giải pháp 2 (Tối ưu Big Data: Keyset Pagination/Cursor - COMMENTED): Phân trang bằng ID cuối cùng.
-- Giải thích: Khi mạng xã hội lớn, user có hàng ngàn bạn. Nếu dùng OFFSET 10000, Database vẫn phải 
-- quét và đếm bỏ 10000 dòng đầu tiên -> cực kỳ chậm. Dùng Cursor (Dựa vào ID cuối cùng của trang trước đó) 
-- giúp truy vấn luôn đạt tốc độ O(1) nhờ tận dụng Index B-Tree.
CREATE PROCEDURE sp_GetFriendsPaged(
    IN p_user_id INT,
    IN p_limit INT,
    IN p_last_seen_friend_id INT -- Chuyển OFFSET thành ID của user cuối cùng hiển thị ở trang trước
)
BEGIN
    SELECT u.user_id, u.username, u.email
    FROM Friends f
    JOIN Users u ON u.user_id = IF(f.user_id = p_user_id, f.friend_id, f.user_id)
    WHERE (f.user_id = p_user_id OR f.friend_id = p_user_id)
      AND f.status = 'accepted'
      AND u.user_id > p_last_seen_friend_id -- Nhảy vọt qua các kết quả đã xem thay vì OFFSET đếm dòng
    ORDER BY u.user_id ASC
    LIMIT p_limit;
END //
*/

DELIMITER ;