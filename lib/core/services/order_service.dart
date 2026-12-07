import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'package:breakfast_buddy/models/order_model.dart';
import 'package:breakfast_buddy/providers/cart_provider.dart';

class OrderService {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;

  Future<String> placeOrder({
    required String customerName,
    required String phone,
    required String address,
    required List<CartItem> items,
    required double totalPrice,
  }) async {
    final user = _auth.currentUser;

    if (user == null) {
      throw Exception('Please login before placing an order.');
    }

    if (items.isEmpty) {
      throw Exception('Your cart is empty.');
    }

    if (customerName.trim().isEmpty ||
        phone.trim().isEmpty ||
        address.trim().isEmpty) {
      throw Exception('Please complete your delivery details.');
    }

    final orderItems = items.map((item) {
      final product = item.product;

      return {
        'productId': product.id,
        'productName': product.name,
        'description': product.description,
        'imageUrl': product.imageUrl,
        'price': product.price,
        'quantity': item.quantity,
        'totalPrice': item.totalPrice,
      };
    }).toList();

    final orderRef = await _firestore.collection('orders').add({
      'userId': user.uid,
      'customerName': customerName.trim(),
      'email': user.email,
      'phone': phone.trim(),
      'address': address.trim(),
      'items': orderItems,
      'subtotal': totalPrice,
      'total': totalPrice,

      // Payment information
      'paymentMethod': 'Cash on Delivery',
      'paymentStatus': 'pending',

      // Order information
      'status': 'pending',
      'createdAt': FieldValue.serverTimestamp(),
    });

    return orderRef.id;
  }

  // All orders of the logged in customer, newest first.
  // Sorting is done in the app so no Firestore composite index is needed.
  Stream<List<OrderModel>> getOrdersForCurrentUser() {
    final user = _auth.currentUser;

    if (user == null) {
      return Stream.value([]);
    }

    return _firestore
        .collection('orders')
        .where('userId', isEqualTo: user.uid)
        .snapshots()
        .map((snapshot) {
          final orders = snapshot.docs
              .map((doc) => OrderModel.fromMap(doc.id, doc.data()))
              .toList();

          orders.sort((a, b) {
            final aTime = a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
            final bTime = b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
            return bTime.compareTo(aTime);
          });

          return orders;
        });
  }

  // Every order in the restaurant, for the admin. Newest first.
  Stream<List<OrderModel>> getAllOrders() {
    return _firestore.collection('orders').snapshots().map((snapshot) {
      final orders = snapshot.docs
          .map((doc) => OrderModel.fromMap(doc.id, doc.data()))
          .toList();

      orders.sort((a, b) {
        final aTime = a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        final bTime = b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        return bTime.compareTo(aTime);
      });

      return orders;
    });
  }

  // Orders of one customer, for the admin user details screen.
  Stream<List<OrderModel>> getOrdersForUser(String userId) {
    return _firestore
        .collection('orders')
        .where('userId', isEqualTo: userId)
        .snapshots()
        .map((snapshot) {
          final orders = snapshot.docs
              .map((doc) => OrderModel.fromMap(doc.id, doc.data()))
              .toList();

          orders.sort((a, b) {
            final aTime = a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
            final bTime = b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
            return bTime.compareTo(aTime);
          });

          return orders;
        });
  }

  // Admin: change the status of an order and let the customer know.
  Future<void> updateOrderStatus(OrderModel order, String newStatus) async {
    if (!OrderModel.statusFlow.contains(newStatus)) {
      throw Exception('Unknown order status.');
    }

    await _firestore.collection('orders').doc(order.id).update({
      'status': newStatus,
      'updatedAt': FieldValue.serverTimestamp(),
      if (newStatus == 'delivered') 'paymentStatus': 'paid',
    });
    // Drop a notification in the customer's inbox so the customer
    // app can show the update on the notifications screen.
    await _firestore
        .collection('users')
        .doc(order.userId)
        .collection('notifications')
        .add({
          'title': 'Order update',
          'body': _statusMessage(order.id, newStatus),
          'orderId': order.id,
          'status': newStatus,
          'isRead': false,
          'createdAt': FieldValue.serverTimestamp(),
        });
  }

  String _statusMessage(String orderId, String status) {
    final shortId = orderId.length > 6 ? orderId.substring(0, 6) : orderId;

    switch (status) {
      case 'preparing':
        return 'Your order #$shortId is being prepared.';
      case 'on_the_way':
        return 'Your order #$shortId is on the way.';
      case 'delivered':
        return 'Your order #$shortId was delivered. Enjoy your breakfast!';
      case 'cancelled':
        return 'Your order #$shortId was cancelled.';
      default:
        return 'Your order #$shortId is pending.';
    }
  }
}
