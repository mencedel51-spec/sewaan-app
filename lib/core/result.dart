// SEWAAN — Result<T>: semua pemanggilan server mengembalikan Result,
// bukan throw mentah. UI menampilkan pesan dari SewaanErrorMessages.
sealed class Result<T> {
  const Result();
  factory Result.ok(T value) = Ok<T>;
  factory Result.fail(String message) = Fail<T>;
  bool get isOk => this is Ok<T>;
  bool get isFail => this is Fail<T>;
  T? get value => this is Ok<T> ? (this as Ok<T>).value : null;
  String? get message => this is Fail<T> ? (this as Fail<T>).message : null;
}

class Ok<T> extends Result<T> {
  final T value;
  const Ok(this.value);
}

class Fail<T> extends Result<T> {
  final String message;
  const Fail(this.message);
}
