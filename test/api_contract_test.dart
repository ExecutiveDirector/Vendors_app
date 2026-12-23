import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final orders = File('lib/src/features/orders/data/orders_api.dart').readAsStringSync();
  final inventory = File('lib/src/features/inventory/data/inventory_api.dart').readAsStringSync();

  test('vendor order list and detail use the vendor-scoped routes', () {
    expect(orders, contains("'/vendors/orders'"));
    expect(orders, contains(r"'/vendors/orders/$id'"));
  });

  test('vendor order status uses PUT and includes the supplied status', () {
    expect(orders, contains(r"'/vendors/orders/$orderId/status'"));
    expect(orders, contains("await ApiClient.dio.put("));
    expect(orders, contains("'status': status"));
  });

  test('manual rider assignment uses the core order assignment endpoint', () {
    expect(orders, contains(r"'/orders/$orderId/assign-rider'"));
    expect(orders, contains("'rider_id': riderId"));
  });

  test('inventory read, adjust and movement endpoints remain consistent', () {
    expect(inventory, contains("'/vendors/inventory'"));
    expect(inventory, contains("'/vendors/inventory/summary'"));
    expect(inventory, contains(r"'/vendors/inventory/$inventoryId/adjust'"));
    expect(inventory, contains(r"'/vendors/inventory/$inventoryId/movements'"));
    expect(inventory, contains("'/vendors/inventory/bulk-adjust'"));
  });

  test('inventory mutations use the intended HTTP methods and payload keys', () {
    expect(inventory, contains("await ApiClient.dio.post("));
    expect(inventory, contains("await ApiClient.dio.put("));
    expect(inventory, contains("'quantity_change': quantityChange"));
    expect(inventory, contains("'product_id': productId"));
    expect(inventory, contains("'outlet_id': outletId"));
  });
}
