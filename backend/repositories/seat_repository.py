from sqlalchemy.orm import Session
from sqlalchemy import text
from fastapi import HTTPException, status
import uuid
from typing import List, Dict, Any

class SeatRepository:
    """
    Production-ready repository handling seat inventory, availability checks,
    and concurrent booking transactions for SmartTrip Ethiopia.
    """

    @staticmethod
    def get_trip_seats(db: Session, trip_id: str) -> List[Dict[str, Any]]:
        """
        Retrieves all seats for a specific trip from the 'trip_seats' table,
        mapping them to clean dictionary objects for frontend consumption.
        """
        query = text("""
            SELECT id, trip_id, seat_label, seat_status, seat_class, extra_fare 
            FROM trip_seats 
            WHERE trip_id = :trip_id
            ORDER BY seat_label ASC;
        """)
        result = db.execute(query, {"trip_id": trip_id}).mappings().all()
        
        seats_list = []
        for row in result:
            seat_dict = dict(row)
            status_val = str(seat_dict.get("seat_status", "")).lower()
            
            # Check if status indicates availability
            is_avail = "available" in status_val
            
            seats_list.append({
                "id": str(seat_dict["id"]),
                "label": seat_dict["seat_label"],
                "is_available": is_avail,
                "seat_class": seat_dict.get("seat_class", "standard"),
                "fare": float(seat_dict["extra_fare"]) if seat_dict["extra_fare"] is not None else 0.0
            })
            
        return seats_list

    @staticmethod
    def get_booked_seat_ids(db: Session, trip_id: str) -> List[str]:
        """
        Fetches all currently confirmed booked seat UUIDs for a given trip
        by joining 'bookings' and 'booking_seats'.
        """
        query = text("""
            SELECT bs.trip_seat_id 
            FROM booking_seats bs
            JOIN bookings b ON bs.booking_id = b.id
            WHERE b.trip_id = :trip_id AND b.status = 'confirmed';
        """)
        result = db.execute(query, {"trip_id": trip_id}).fetchall()
        return [str(row[0]) for row in result if row[0]]

    @staticmethod
    def create_secure_booking(
        db: Session,
        trip_id: str,
        user_id: str,
        seat_ids: List[str],
        passenger_name: str,
        passenger_phone: str,
        passenger_email: str,
        total_amount: float
    ) -> Dict[str, Any]:
        """
        Executes an atomic transaction for booking seats:
        1. Locks target seats using FOR UPDATE to prevent race conditions.
        2. Validates real-time availability.
        3. Creates the booking record in 'bookings'.
        4. Maps seats in 'booking_seats'.
        5. Updates seat status to 'booked' and decreases 'available_seats' in 'trips'.
        """
        if not seat_ids:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="No seats were provided for booking."
            )

        try:
            # 1. Lock and fetch target seats to prevent double booking (Row-level locking)
            lock_query = text("""
                SELECT id, seat_label, seat_status 
                FROM trip_seats 
                WHERE id = ANY(:seat_ids) AND trip_id = :trip_id
                FOR UPDATE;
            """)
            locked_seats = db.execute(lock_query, {
                "seat_ids": seat_ids,
                "trip_id": trip_id
            }).mappings().all()

            if len(locked_seats) != len(seat_ids):
                raise HTTPException(
                    status_code=status.HTTP_400_BAD_REQUEST,
                    detail="One or more selected seats are invalid for this trip."
                )

            # 2. Validate availability for every requested seat
            for seat in locked_seats:
                status_val = str(seat["seat_status"]).lower()
                if "available" not in status_val:
                    raise HTTPException(
                        status_code=status.HTTP_409_CONFLICT,
                        detail=f"Seat '{seat['seat_label']}' has already been booked. Please choose another."
                    )

            # 3. Verify trip capacity and existence
            trip_query = text("""
                SELECT available_seats FROM trips WHERE id = :trip_id FOR UPDATE;
            """)
            trip = db.execute(trip_query, {"trip_id": trip_id}).fetchone()
            
            if not trip:
                raise HTTPException(
                    status_code=status.HTTP_404_NOT_FOUND,
                    detail="The requested trip could not be found."
                )
            
            current_available = trip[0]
            if current_available < len(seat_ids):
                raise HTTPException(
                    status_code=status.HTTP_400_BAD_REQUEST,
                    detail="Not enough available seats left on this trip."
                )

            # 4. Generate unique identifiers
            booking_id = str(uuid.uuid4())
            booking_reference = f"TRIP-{uuid.uuid4().hex[:6].upper()}"

            # 5. Insert into 'bookings' table
            insert_booking = text("""
                INSERT INTO bookings (
                    id, booking_reference, user_id, trip_id, 
                    passenger_name, passenger_phone, passenger_email, 
                    seat_count, subtotal, service_fee, discount_amount, 
                    total_amount, currency, status, created_at, updated_at
                )
                VALUES (
                    :id, :booking_reference, :user_id, :trip_id, 
                    :passenger_name, :passenger_phone, :passenger_email, 
                    :seat_count, :subtotal, 0.00, 0.00, 
                    :total_amount, 'ETB', 'confirmed', NOW(), NOW()
                );
            """)
            db.execute(insert_booking, {
                "id": booking_id,
                "booking_reference": booking_reference,
                "user_id": user_id,
                "trip_id": trip_id,
                "passenger_name": passenger_name,
                "passenger_phone": passenger_phone,
                "passenger_email": passenger_email,
                "seat_count": len(seat_ids),
                "subtotal": total_amount,
                "total_amount": total_amount
            })

            # 6. Insert into 'booking_seats' and update 'trip_seats' status
            per_seat_price = total_amount / len(seat_ids)
            for seat_id in seat_ids:
                db.execute(text("""
                    INSERT INTO booking_seats (id, booking_id, trip_seat_id, seat_price, created_at)
                    VALUES (:id, :booking_id, :trip_seat_id, :seat_price, NOW());
                """), {
                    "id": str(uuid.uuid4()),
                    "booking_id": booking_id,
                    "trip_seat_id": seat_id,
                    "seat_price": per_seat_price
                })

                db.execute(text("""
                    UPDATE trip_seats 
                    SET seat_status = 'booked', updated_at = NOW()
                    WHERE id = :seat_id;
                """), {"seat_id": seat_id})

            # 7. Update available seat count in 'trips' table
            db.execute(text("""
                UPDATE trips 
                SET available_seats = available_seats - :count, updated_at = NOW()
                WHERE id = :trip_id;
            """), {
                "count": len(seat_ids),
                "trip_id": trip_id
            })

            # Commit the entire transaction
            db.commit()

            return {
                "booking_id": booking_id,
                "booking_reference": booking_reference,
                "total_amount": total_amount,
                "status": "confirmed"
            }

        except HTTPException as he:
            db.rollback()
            raise he
        except Exception as e:
            db.rollback()
            raise HTTPException(
                status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
                detail=f"An unexpected error occurred during booking: {str(e)}"
            )