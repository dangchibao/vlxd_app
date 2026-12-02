import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:vlxd_app/data/firestore_repository.dart';
import 'package:vlxd_app/domain/shop.dart';

// Uses only the local Super Admin review emulator and its synthetic operator.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Windows writes one named sale per store for external review', (
    _,
  ) async {
    const run = String.fromEnvironment('V9_RUN');
    expect(run, matches(RegExp(r'^V9-[0-9]+$')));
    final app = await Firebase.initializeApp(
      options: const FirebaseOptions(
        apiKey: 'emulator-only-api-key',
        appId: '1:123:web:emulator',
        messagingSenderId: '123',
        projectId: 'demo-vlxd-superadmin',
      ),
    );
    final auth = FirebaseAuth.instanceFor(app: app);
    await auth.useAuthEmulator('127.0.0.1', 9199);
    final db = FirebaseFirestore.instanceFor(app: app);
    db.settings = const Settings(persistenceEnabled: false);
    db.useFirestoreEmulator('127.0.0.1', 8181);
    final credential = await auth.signInWithEmailAndPassword(
      email: 'v9-cross@example.test',
      password: 'Local-only-review-9029',
    );
    final actor = Actor(credential.user!.uid, Role.owner);
    for (final store in ['bay-hai', 'hai-soc']) {
      final repository = FirestoreRepository(db, storeId: store);
      final price = store == 'bay-hai' ? 100000 : 110000;
      await repository.transact((data, actor) {
        data.saveProduct(
          Product(
            id: run,
            code: run,
            name: 'Gạch $run $store',
            size: '',
            supplier: 'V9',
            price: price,
            ratio: 0,
          ),
          actor,
        );
        data.receive(
          run,
          30000,
          60000,
          DateTime.utc(2026, 11, 29),
          actor,
          'LOT-$run',
        );
      }, actor);
      for (var retry = 0; retry < 2; retry++) {
        await repository.transact(
          (data, actor) => data.checkout(
            requestId: run,
            lines: [CartLine(run, 10000)],
            customerId: '',
            paid: price,
            ship: 0,
            hold: false,
            actor: actor,
          ),
          actor,
        );
      }
      final data = await repository.load();
      expect(data.product(run).stock, 20000);
      expect(
        data.orders.where((o) => o['requestId'] == run).single['total'],
        price,
      );
    }
  });
}
