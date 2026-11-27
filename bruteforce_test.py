import time
import hashlib
import bcrypt

target_pass = "pass: Tryniak"

dictionary = [f"candidate_{i}" for i in range(19)] + [target_pass]

print("[*] Початок брутфорс-тестування...")

hash_sha256 = hashlib.sha256(target_pass.encode()).hexdigest()

start_sha = time.perf_counter_ns()
for cand in dictionary:
    if hashlib.sha256(cand.encode()).hexdigest() == hash_sha256:
        break
end_sha = time.perf_counter_ns()
sha_time_us = (end_sha - start_sha) / 1000

salt = bcrypt.gensalt(rounds=12)
hash_bcrypt = bcrypt.hashpw(target_pass.encode(), salt)

start_bc = time.perf_counter_ns()
for cand in dictionary:
    if bcrypt.checkpw(cand.encode(), hash_bcrypt):
        break
end_bc = time.perf_counter_ns()
bc_time_us = (end_bc - start_bc) / 1000

# Виведення результатів
print(f"[+] Час брутфорсу SHA-256: {sha_time_us:.2f} мікросекунд")
print(f"[+] Час брутфорсу bcrypt (12 раундів): {bc_time_us:.2f} мікросекунд")


