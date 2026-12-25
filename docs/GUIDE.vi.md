# Hướng dẫn

Repo này gồm một dịch vụ đặt hàng nhỏ và toàn bộ nền tảng để build, triển khai và theo dõi
nó. Mọi thứ chạy trên máy cá nhân, không cần tài khoản AWS và không tốn tiền.

## Chuẩn bị

- Docker, cấp khoảng 8 GB RAM (thêm 5 GB nếu chạy cả GitLab)
- kind, kubectl, git, curl, python3
- Trên Windows: dùng WSL 2 và bật WSL integration trong Docker Desktop

## Chạy

```sh
git clone https://github.com/Hung-00/aws-eks-gitops.git && cd aws-eks-gitops
scripts/cluster-up.sh    # tạo cluster kind và registry chứa image
scripts/bootstrap.sh     # cài Gitea và Argo CD, sau đó Argo CD tự triển khai phần còn lại
scripts/wait.sh          # chờ đến khi mọi thứ Healthy, mất vài phút
scripts/verify.sh        # kiểm tra từng công cụ
scripts/jenkins-up.sh    # Jenkins: http://localhost:8081, user admin
scripts/gitlab-up.sh     # tùy chọn, GitLab: http://localhost:8082, user root
```

Mật khẩu của Jenkins, Gitea và Grafana nằm trong `.local/password`. Khi xong, chạy
`scripts/down.sh` để xóa toàn bộ.

## Một đơn hàng đi qua hệ thống

1. `POST /api/orders`: `orders-api` lưu đơn vào DynamoDB với trạng thái `pending`, rồi gửi
   một message vào SQS.
2. `orders-worker` nhận message và đổi trạng thái thành `confirmed`.
3. Nếu xử lý lỗi ba lần, SQS chuyển message sang dead-letter queue.

```sh
kubectl -n orders-dev port-forward svc/orders-api 8000:80
curl localhost:8000/api/orders -H 'Content-Type: application/json' -d '{"sku":"mouse","qty":10}'
curl localhost:8000/api/orders/<order_id>
```

## Thử từng công cụ

**Argo CD tự sửa thay đổi thủ công.** Chạy lệnh dưới, Argo CD sẽ đưa prod về lại 2 pod:

```sh
kubectl -n orders-prod scale deploy/orders-api --replicas=1
kubectl -n orders-prod get pods -w
```

**CI/CD.** Sửa code trong `app/`, commit, rồi chạy `scripts/push.sh`. Jenkins phát hiện commit
trong vòng một phút, build image và ghi tag mới vào `deploy/overlays/dev`. Để đưa lên prod,
chọn *Build with Parameters* với `ACTION=promote`.

**Cảnh báo.** Gọi `/api/chaos` liên tục khoảng hai phút (chỉ bật ở dev). Cảnh báo
`OrdersHighErrorRate` sẽ hiện trong Alertmanager và Grafana.

**Log.** Trong Kibana, mở *Discover*, chọn "Orders logs". Tìm theo `request_id` sẽ thấy cả log
của API lẫn worker cho cùng một đơn hàng.

## Câu hỏi có thể gặp khi phỏng vấn

**GitOps khác gì CI chạy `kubectl apply`?** CI chỉ commit vào git. Argo CD ở trong cluster tự
kéo về. CI không giữ quyền truy cập cluster, git là lịch sử triển khai, và thay đổi thủ công bị
đưa về như cũ.

**Rollback thế nào?** `git revert` commit đổi tag. Không dùng `kubectl rollout undo`, vì Argo CD
sẽ đưa về đúng những gì git ghi.

**Vì sao prod không build lại image?** Để prod chạy đúng image đã kiểm tra ở dev. Bước promote
chỉ chép tag.

**Làm sao tránh pipeline tự kích hoạt vòng lặp?** Commit đổi tag do `ci-bot` tạo. Cả hai pipeline
đều bỏ qua commit của `ci-bot`.

**Pod lấy quyền AWS bằng cách nào?** Trên EKS dùng Pod Identity: service account `orders` được
gắn với một IAM role chỉ có quyền trên một bảng và một queue. Không lưu access key.

**SQS gửi trùng message thì sao?** Worker chỉ cập nhật khi đơn còn `pending` (conditional
update), nên xử lý lại không gây hại.

**Vì sao `/healthz` không kiểm tra DynamoDB?** Nếu AWS lỗi, khởi động lại pod không giúp gì mà
còn làm mọi pod cùng chết.

**Điểm yếu của repo này?** Xem mục *Known limits* trong [README](../README.md). Nói thẳng:
phần AWS mới deploy thử một lần ngày 25/12/2026, chưa chạy production; trên máy cá nhân, DynamoDB
và SQS chạy qua Moto.
