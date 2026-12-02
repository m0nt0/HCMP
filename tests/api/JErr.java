// Used by misc_test.py (xDBC Error Log): makes a JDBC client hit a SQL error so IRIS records an xDBC
// error. Run inside the IRIS container: java -cp <intersystems-jdbc jar> JErr.java
import java.sql.*;

public class JErr {
    public static void main(String[] a) throws Exception {
        Class.forName("com.intersystems.jdbc.IRISDriver");
        try (Connection c = DriverManager.getConnection("jdbc:IRIS://localhost:1972/USER", "_SYSTEM", "sys")) {
            try { c.createStatement().executeQuery("SELECT * FROM NoSuch.Table"); } catch (SQLException e) { /* expected */ }
        }
    }
}
